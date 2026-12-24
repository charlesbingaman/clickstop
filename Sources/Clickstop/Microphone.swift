import Assist
import AVFoundation
import Combine
import CoreAudio

/// A microphone in this Mac, plugged into it, or nearby.
struct Microphone: Codable, Hashable, Identifiable {
    /// What macOS calls it, the same after it was unplugged.
    var id: String
    var name: String
    /// AirPods and the like. They need a moment to turn the microphone on, and play sound in call quality until it is off again.
    var isBluetooth: Bool?
}

/// The microphones there are now, and the one the Mac uses by itself.
@MainActor
final class Microphones: ObservableObject {
    @Published private(set) var all: [Microphone] = []
    @Published private(set) var usual: Microphone?
    /// After every look, also if nothing is different: a headset can come back as a new device under its old name.
    let looked = PassthroughSubject<Void, Never>()

    init() {
        // Asking for the first time can take a while, and may not hold up the start of the app.
        Task { await look() }
        guard DemoVoice.shared == nil else { return }
        for what in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var address = SoundDevice.address(what)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in Task { @MainActor in await self?.look() } }
        }
    }

    /// The chosen one, or the Mac's own choice if there is none or it is not connected.
    func best(for choice: Microphone?) -> Microphone? { choice.flatMap { choice in all.first { $0.id == choice.id } } ?? usual ?? all.first }

    func look() async {
        let (found, usual) = await Task.detached { Self.find() }.value
        if found != all { all = found }
        if usual != self.usual { self.usual = usual }
        looked.send()
    }

    private nonisolated static func find() -> (all: [Microphone], usual: Microphone?) {
        if let demo = DemoVoice.shared { return ([demo.microphone], demo.microphone) }
        let found = SoundDevice.all.compactMap(\.microphone), usual = SoundDevice.usual?.uid
        return (found, found.first { $0.id == usual } ?? found.first)
    }
}

/// A device as Core Audio knows it. Its number is new each time it is connected.
struct SoundDevice: Equatable {
    let id: AudioDeviceID

    static var all: [SoundDevice] {
        var address = Self.address(kAudioHardwarePropertyDevices), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size).map(SoundDevice.init)
    }

    /// What is chosen in System Settings, under Sound.
    static var usual: SoundDevice? {
        let id: AudioDeviceID? = SoundDevice(id: AudioDeviceID(kAudioObjectSystemObject)).read(kAudioHardwarePropertyDefaultInputDevice, 0)
        return id.flatMap { $0 == 0 ? nil : SoundDevice(id: $0) }
    }

    static func named(_ uid: String) -> SoundDevice? { all.first { $0.uid == uid } }

    var uid: String? { text(kAudioDevicePropertyDeviceUID) }
    var rate: Double { read(kAudioDevicePropertyNominalSampleRate, 0.0) ?? 0 }

    /// Nil for speakers, and for what macOS builds for itself.
    var microphone: Microphone? {
        guard hasInput, read(kAudioDevicePropertyIsHidden, UInt32(0)) != 1, let uid, !uid.hasPrefix("CADefaultDeviceAggregate"), let name = text(kAudioObjectPropertyName) else { return nil }
        let way = read(kAudioDevicePropertyTransportType, UInt32(0))
        return Microphone(id: uid, name: name, isBluetooth: way == kAudioDeviceTransportTypeBluetooth || way == kAudioDeviceTransportTypeBluetoothLE)
    }

    private var hasInput: Bool {
        var address = Self.address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), size = UInt32(0)
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private func read<Value>(_ what: AudioObjectPropertySelector, _ empty: Value) -> Value? {
        var address = Self.address(what), value = empty, size = UInt32(MemoryLayout<Value>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0) } == noErr ? value : nil
    }

    private func text(_ what: AudioObjectPropertySelector) -> String? {
        var address = Self.address(what), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard withUnsafeMutablePointer(to: &value, { AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0) }) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func address(_ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}

/// The sound of one microphone, on its way to the speech recognition. It is measured and passed on, and never kept.
protocol SoundSource: AnyObject {
    /// False once it is gone, even if one of the same name came back.
    var isThere: Bool { get }
    func start() throws
    func stop()
}

/// Turns sound of any kind into the kind that the speech recognition wants. Used on one queue only.
final class SoundConverter {
    /// What arrives, for the log: "48000 Hz, 1 channel".
    private(set) var kind = ""
    private let format: AVAudioFormat
    private var channel = VoiceChannel()
    private var converter: AVAudioConverter?

    init(to format: AVAudioFormat) { self.format = format }

    /// - Parameter samples: one sample of every channel after the other.
    func convert(_ samples: [Float], channels: Int, rate: Double) -> (sound: AVAudioPCMBuffer, loudness: Loudness, length: Double)? {
        let voice = channel.pick(from: samples, channels: channels)
        guard !voice.isEmpty, rate > 0, let own = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: own, frameCapacity: AVAudioFrameCount(voice.count)), let room = buffer.floatChannelData?[0] else { return nil }
        voice.withUnsafeBufferPointer { room.update(from: $0.baseAddress!, count: voice.count) }
        buffer.frameLength = AVAudioFrameCount(voice.count)
        // A headset changes its rate when it starts to listen.
        if converter?.inputFormat != own {
            converter = AVAudioConverter(from: own, to: format)
            kind = "\(Int(rate)) Hz, \(channels) \(channels == 1 ? "channel" : "channels")"
        }
        let space = AVAudioFrameCount((Double(voice.count) * format.sampleRate / rate).rounded(.up)) + 32
        guard let converter, let target = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: space) else { return nil }
        var isGiven = false
        converter.convert(to: target, error: nil) { _, status in
            status.pointee = isGiven ? .noDataNow : .haveData
            defer { isGiven = true }
            return isGiven ? nil : buffer
        }
        return (target, Loudness(voice), Double(voice.count) / rate)
    }
}

/// What a source tells about a moment of sound.
struct SoundMoment: @unchecked Sendable {
    /// Made for this moment, and used by nobody else.
    let sound: AVAudioPCMBuffer
    let loudness: Loudness
    let length: Double
    let kind: String
}

/// Listens to one microphone, by asking the device itself. AirPods change from 48000 to 24000 Hz a moment after something
/// listens to them. Apple's capture session goes silent then, and the audio engine starts over; the device just goes on.
final class MicrophoneSource: SoundSource, @unchecked Sendable {
    private let microphone: Microphone
    private let device: SoundDevice
    private let queue = DispatchQueue(label: "app.opentether.microphone", qos: .userInitiated)
    private let converter: SoundConverter
    private let hear: @Sendable (SoundMoment) -> Void
    private var listener: AudioDeviceIOProcID?

    /// - Parameter hear: called on a queue of its own.
    init(_ microphone: Microphone, format: AVAudioFormat, hear: @escaping @Sendable (SoundMoment) -> Void) throws {
        guard let device = SoundDevice.named(microphone.id) else { throw VoiceFault.noMicrophone }
        (self.microphone, self.device, converter, self.hear) = (microphone, device, SoundConverter(to: format), hear)
    }

    deinit { stop() }

    var isThere: Bool { SoundDevice.named(microphone.id) == device }

    func start() throws {
        let isReady = AudioDeviceCreateIOProcIDWithBlock(&listener, device.id, queue) { [weak self] _, sound, _, _, _ in self?.take(sound) } == noErr
        guard isReady, AudioDeviceStart(device.id, listener) == noErr else {
            stop()
            throw VoiceFault.busy(microphone.name)
        }
    }

    func stop() {
        guard let listener else { return }
        AudioDeviceStop(device.id, listener)
        AudioDeviceDestroyIOProcID(device.id, listener)
        self.listener = nil
    }

    /// Core Audio always sends plain numbers here, one sample of every channel after the other.
    private func take(_ list: UnsafePointer<AudioBufferList>) {
        let parts = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list)).compactMap { part -> (samples: UnsafeBufferPointer<Float>, channels: Int)? in
            guard let data = part.mData, part.mNumberChannels > 0 else { return nil }
            return (UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(part.mDataByteSize) / MemoryLayout<Float>.size), Int(part.mNumberChannels))
        }
        guard let first = parts.first else { return }
        var samples = Array(first.samples), channels = first.channels
        // Some sound interfaces have a stream for each pair of sockets.
        if parts.count > 1 {
            let frames = parts.map { $0.samples.count / $0.channels }.min() ?? 0
            channels = parts.map(\.channels).reduce(0, +)
            samples = (0..<frames).flatMap { frame in parts.flatMap { part in (0..<part.channels).map { part.samples[frame * part.channels + $0] } } }
        }
        guard let (sound, loudness, length) = converter.convert(samples, channels: channels, rate: device.rate) else { return }
        hear(SoundMoment(sound: sound, loudness: loudness, length: length, kind: converter.kind))
    }
}

/// `--demo --demo-voice <sound file>` speaks into a simulated microphone, as nobody talks to a Mac that tests itself.
/// The sound is played once, and then the room is quiet. What the app answers comes back into it, as from a loudspeaker.
struct DemoVoice {
    let file: URL
    var microphone: Microphone { Microphone(id: "demo", name: "Demo Microphone") }

    /// The tests put their own sound here.
    nonisolated(unsafe) static var shared: DemoVoice? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard Storage.isTryout, let index = arguments.firstIndex(of: "--demo-voice"), arguments.indices.contains(index + 1) else { return nil }
        return DemoVoice(file: URL(fileURLWithPath: arguments[index + 1]))
    }()
    static let echo = DemoEcho()
}

/// The way of the app's own voice through the room of a try-out.
final class DemoEcho: @unchecked Sendable {
    /// What the Mac's voice hands over, bit by bit.
    final class Pieces: @unchecked Sendable {
        private let lock = NSLock()
        private var samples: [Float] = [], rate = 22_050.0, isOver = false

        var isWhole: Bool { lock.withLock { isOver } }
        var all: (samples: [Float], rate: Double) { lock.withLock { (samples, rate) } }

        func finish() { lock.withLock { isOver = true } }

        func add(_ buffer: AVAudioPCMBuffer) {
            let count = Int(buffer.frameLength), step = buffer.stride
            let new: [Float] = if let data = buffer.floatChannelData?[0] { (0..<count).map { data[$0 * step] } } else if let data = buffer.int16ChannelData?[0] { (0..<count).map { Float(data[$0 * step]) / 32_768 } } else { [] }
            lock.withLock { (samples, rate) = (samples + new, buffer.format.sampleRate) }
        }
    }

    private let lock = NSLock()
    private var samples: [Float] = [], rate = 1.0, place = 0.0

    /// - Returns: How long it takes, in seconds.
    func play(_ pieces: Pieces) -> Double {
        let (new, itsRate) = pieces.all
        // Sound takes a moment from the app to the loudspeaker.
        lock.withLock { (samples, rate, place) = (new, itsRate, -0.15 * itsRate) }
        return Double(new.count) / itsRate + 0.15
    }

    func clear() { lock.withLock { samples = [] } }

    /// The next part, for a microphone with another rate.
    func next(_ count: Int, rate wanted: Double) -> [Float] {
        lock.withLock {
            (0..<count).map { _ in
                defer { place += rate / wanted }
                let index = Int(place)
                return place >= 0 && samples.indices.contains(index) ? samples[index] * 0.6 : 0
            }
        }
    }
}

/// Plays a sound file as if it came from a microphone, in pieces of a fiftieth of a second.
final class DemoSource: SoundSource, @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.opentether.microphone.demo", qos: .userInitiated)
    private let samples: [Float]
    private let channels: Int
    private let rate: Double
    private let converter: SoundConverter
    private let hear: @Sendable (SoundMoment) -> Void
    private var timer: (any DispatchSourceTimer)?
    private var place = 0
    let isThere = true

    init(_ voice: DemoVoice, format: AVAudioFormat, hear: @escaping @Sendable (SoundMoment) -> Void) throws {
        let file = try AVAudioFile(forReading: voice.file, commonFormat: .pcmFormatFloat32, interleaved: true)
        channels = Int(file.processingFormat.channelCount)
        rate = file.processingFormat.sampleRate
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { throw VoiceFault.noMicrophone }
        try file.read(into: buffer)
        guard let data = buffer.floatChannelData?[0] else { throw VoiceFault.noMicrophone }
        samples = Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength) * channels))
        (converter, self.hear) = (SoundConverter(to: format), hear)
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue), step = Int(rate / 50)
        timer.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let echo = DemoVoice.echo.next(step, rate: rate)
            let piece = (0..<(step * channels)).map { index -> Float in
                let own = self.place + index < self.samples.count ? self.samples[self.place + index] : 0
                // Even a quiet room is never quite silent.
                return own + echo[index / self.channels] + Float.random(in: -0.0006...0.0006)
            }
            place += step * channels
            guard let (sound, loudness, length) = converter.convert(piece, channels: channels, rate: rate) else { return }
            hear(SoundMoment(sound: sound, loudness: loudness, length: length, kind: converter.kind))
        }
        timer.resume()
        self.timer = timer
    }

    func stop() { timer?.cancel() }
}
