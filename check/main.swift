import Assist
import AVFoundation
import CoreAudio
import Foundation

setvbuf(stdout, nil, _IONBF, 0)
final class Tally: @unchecked Sendable {
    let lock = NSLock()
    var buffers = 0, frames = 0, loudest = -120.0, kinds: [String] = []
    func add(_ frames: Int, _ sound: Loudness, _ kind: String) { lock.withLock { buffers += 1; self.frames += frames; loudest = max(loudest, sound.decibels); if kinds.last != kind { kinds.append(kind) } } }
    func take() -> String { lock.withLock { defer { (buffers, frames, loudest) = (0, 0, -120) }; return "\(buffers) pieces, \(frames) frames, loudest \(Int(loudest)) dB, kinds \(kinds)" } }
}
func device(_ uid: String) -> AudioDeviceID {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var id = AudioDeviceID(0), size = UInt32(4), name = uid as CFString
    withUnsafePointer(to: &name) { _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &id) }
    return id
}
func set(_ rate: Double, _ id: AudioDeviceID) {
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), rate = rate
    print("  set \(Int(rate)) Hz:", AudioObjectSetPropertyData(id, &address, 0, nil, 8, &rate))
}
func makeDefault(_ id: AudioDeviceID) {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), id = id
    print("  default input:", AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, 4, &id))
}
/// Speaks into the virtual device without a pause.
func speak(_ name: String) -> Process {
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = ["-a", name, String(repeating: "Camera, next set. Two stops down. ", count: 40)]
    try! say.run()
    return say
}

print("microphone permission:", AVCaptureDevice.authorizationStatus(for: .audio).rawValue, "(3 is allowed)")
let microphones = Microphones()
await microphones.look()
print("microphones:", microphones.all, "\nusual:", microphones.usual as Any)
guard let hole = microphones.all.first(where: { $0.name.contains("BlackHole") }) else { print("NO VIRTUAL DEVICE"); exit(2) }
let id = device(hole.id), wanted = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
set(48000, id)
makeDefault(id)
try await Task.sleep(for: .seconds(1))
await microphones.look()
print("usual now:", microphones.usual?.name ?? "none")


func rate(_ id: AudioDeviceID) -> Double {
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), rate = 0.0, size = UInt32(8)
    AudioObjectGetPropertyData(id, &address, 0, nil, &size, &rate)
    return rate
}
final class Plain: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession(), output = AVCaptureAudioDataOutput(), queue = DispatchQueue(label: "q"), tally = Tally()
    var printed = false
    init(_ uid: String, settings: [String: Any]?) throws {
        super.init()
        session.addInput(try AVCaptureDeviceInput(device: AVCaptureDevice(uniqueID: uid)!))
        if let settings { output.audioSettings = settings }
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let basic = sample.formatDescription?.audioStreamBasicDescription else { return }
        tally.add(sample.numSamples, Loudness(middle: Float(pow(10, (connection.audioChannels.first?.averagePowerLevel ?? -120) / 20)), peak: 1), "\(Int(basic.mSampleRate)) Hz \(basic.mBitsPerChannel) bits flags \(basic.mFormatFlags) \(basic.mChannelsPerFrame) ch")
    }
}
let floats: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false]

func trial(_ name: String, _ tally: Tally, changed: () -> Void = {}) async throws {
    print("\n\(name)")
    let talk = speak(hole.name)
    try await Task.sleep(for: .seconds(3))
    print("  3 s at 48000:", tally.take())
    for new in [24000.0, 16000, 48000] {
        set(new, id)
        try await Task.sleep(for: .milliseconds(300))
        changed()
        try await Task.sleep(for: .milliseconds(2700))
        print("  3 s after \(Int(new)), now \(Int(rate(id))):", tally.take())
    }
    talk.terminate()
    try await Task.sleep(for: .milliseconds(500))
}

do {
    let a = try Plain(hole.id, settings: nil)
    a.session.startRunning()
    try await trial("A: capture session, the microphone's own format", a.tally)
    a.session.stopRunning()
    let b = try Plain(hole.id, settings: floats)
    b.session.startRunning()
    try await trial("B: floats, stopped and started after the change", b.tally) { b.session.stopRunning(); b.session.startRunning() }
    b.session.stopRunning()
    final class Box { var plain: Plain? }
    let box = Box(), all = Tally()
    box.plain = try Plain(hole.id, settings: floats)
    box.plain?.session.startRunning()
    print("\nC: a new session after the change")
    let talk = speak(hole.name)
    for new in [24000.0, 48000] {
        try await Task.sleep(for: .seconds(1))
        set(new, id)
        try await Task.sleep(for: .milliseconds(300))
        box.plain?.session.stopRunning()
        let start = Date()
        box.plain = try Plain(hole.id, settings: floats)
        box.plain?.session.startRunning()
        print("  took", Int(Date().timeIntervalSince(start) * 1000), "ms")
        try await Task.sleep(for: .seconds(3))
        print("  3 s after \(Int(new)):", box.plain!.tally.take())
    }
    talk.terminate()
    box.plain?.session.stopRunning()
    _ = all
}
do {
    // The device itself, without a session.
    let tally = Tally()
    var proc: AudioDeviceIOProcID?
    func format() -> AudioStreamBasicDescription {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamFormat, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain), found = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &found)
        return found
    }
    print("\nD format:", format())
    let queue = DispatchQueue(label: "io", qos: .userInitiated)
    print("D create:", AudioDeviceCreateIOProcIDWithBlock(&proc, id, queue) { _, input, _, _, _ in
        let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = list.first, let data = first.mData else { return }
        let count = Int(first.mDataByteSize) / 4, channels = Int(first.mNumberChannels)
        tally.add(count / max(channels, 1), Loudness(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count)), "\(list.count) buffers \(channels) ch \(Int(rate(id))) Hz")
    }, "start:", AudioDeviceStart(id, proc))
    try await trial("D: the device itself", tally)
    AudioDeviceStop(id, proc)
    AudioDeviceDestroyIOProcID(id, proc!)
}
exit(0)
