import Assist
import AVFoundation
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

    private var watchers: [any NSObjectProtocol] = []

    init() {
        // Asking for the first time can take a while, and may not hold up the start of the app.
        Task { await look() }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            watchers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in await self?.look() } })
        }
        var address = Self.usualAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in Task { @MainActor in await self?.look() } }
    }

    /// The chosen one, or the Mac's own choice if there is none or it is not connected.
    func best(for choice: Microphone?) -> Microphone? { choice.flatMap { choice in all.first { $0.id == choice.id } } ?? usual ?? all.first }

    func look() async {
        let (found, usual) = await Task.detached { Self.find() }.value
        if found != all { all = found }
        if usual != self.usual { self.usual = usual }
    }

    private nonisolated static func find() -> (all: [Microphone], usual: Microphone?) {
        if let demo = DemoVoice.shared { return ([demo.microphone], demo.microphone) }
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
            .map { Microphone(id: $0.uniqueID, name: $0.localizedName, isBluetooth: bluetooth.contains(UInt32(bitPattern: $0.transportType))) }
        let id = usualID() ?? AVCaptureDevice.default(for: .audio)?.uniqueID
        return (found, found.first { $0.id == id } ?? found.first)
    }

    private nonisolated static let bluetooth = [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE]
    private nonisolated static let usualAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    /// What is chosen in System Settings, under Sound.
    private nonisolated static func usualID() -> String? {
        var address = usualAddress, device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != 0 else { return nil }
        address.mSelector = kAudioDevicePropertyDeviceUID
        var id: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &id) == noErr else { return nil }
        return id?.takeRetainedValue() as String?
    }
}

/// The sound of one microphone, on its way to the speech recognition. It is measured and passed on, and never kept.
protocol SoundSource: AnyObject {
    func start()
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

/// Listens to one microphone. Unlike Apple's audio engine it does not touch the speakers, and does not stop when headphones are plugged in.
final class MicrophoneSource: NSObject, SoundSource, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    /// Starting takes a moment, and may not hold up the sound.
    private let control = DispatchQueue(label: "app.opentether.microphone.control", qos: .userInitiated)
    private let queue = DispatchQueue(label: "app.opentether.microphone", qos: .userInitiated)
    private let converter: SoundConverter
    private let hear: @Sendable (SoundMoment) -> Void
    private var watcher: (any NSObjectProtocol)?

    /// - Parameters:
    ///   - fail: what went wrong while listening, on any queue.
    ///   - hear: called on a queue of its own.
    init(_ microphone: Microphone, format: AVAudioFormat, fail: @escaping @Sendable (String) -> Void, hear: @escaping @Sendable (SoundMoment) -> Void) throws {
        (converter, self.hear) = (SoundConverter(to: format), hear)
        super.init()
        guard let device = AVCaptureDevice(uniqueID: microphone.id) else { throw VoiceFault.noMicrophone }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw VoiceFault.busy(microphone.name) }
        // Plain numbers, whatever the microphone sends. Its rate and channels stay.
        output.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false]
        output.setSampleBufferDelegate(self, queue: queue)
        session.addInput(input)
        session.addOutput(output)
        watcher = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { note in
            fail((note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription ?? "The microphone stopped.")
        }
    }

    deinit { if let watcher { NotificationCenter.default.removeObserver(watcher) } }

    func start() { control.async { self.session.startRunning() } }

    func stop() {
        output.setSampleBufferDelegate(nil, queue: nil)
        control.async { self.session.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let kind = sample.formatDescription?.audioStreamBasicDescription, kind.mFormatID == kAudioFormatLinearPCM, kind.mBitsPerChannel == 32, kind.mChannelsPerFrame > 0,
              let block = sample.dataBuffer else { return }
        let count = block.dataLength / MemoryLayout<Float>.size
        let samples = [Float](unsafeUninitializedCapacity: count) { room, filled in
            guard count > 0, let start = room.baseAddress else { return filled = 0 }
            let isCopied = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Float>.size, destination: start) == noErr
            filled = isCopied ? count : 0
        }
        guard let (sound, loudness, length) = converter.convert(samples, channels: Int(kind.mChannelsPerFrame), rate: kind.mSampleRate) else { return }
        hear(SoundMoment(sound: sound, loudness: loudness, length: length, kind: converter.kind))
    }
}

/// `--demo --demo-voice <sound file>` speaks into a simulated microphone, over and over, as nobody talks to a Mac that tests itself.
struct DemoVoice {
    let file: URL
    var microphone: Microphone { Microphone(id: "demo", name: "Demo Microphone") }

    static let shared: DemoVoice? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard Storage.isTryout, let index = arguments.firstIndex(of: "--demo-voice"), arguments.indices.contains(index + 1) else { return nil }
        return DemoVoice(file: URL(fileURLWithPath: arguments[index + 1]))
    }()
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
        let timer = DispatchSource.makeTimerSource(queue: queue), step = Int(rate / 50) * channels
        timer.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            guard let self, samples.count > step else { return }
            if place + step > samples.count { place = 0 }
            let piece = Array(samples[place..<(place + step)])
            place += step
            guard let (sound, loudness, length) = converter.convert(piece, channels: channels, rate: rate) else { return }
            hear(SoundMoment(sound: sound, loudness: loudness, length: length, kind: converter.kind))
        }
        timer.resume()
        self.timer = timer
    }

    func stop() { timer?.cancel() }
}
