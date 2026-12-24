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

print("\nNEW: capture session")
let new = Tally()
let source = try MicrophoneSource(hole, format: wanted, fail: { print("  FAIL:", $0) }) { new.add(Int($0.sound.frameLength), $0.loudness, $0.kind) }
source.start()
try await Task.sleep(for: .seconds(2))
print("  2 s of silence:", new.take())
var talk = speak(hole.name)
try await Task.sleep(for: .seconds(4))
print("  4 s of speech at 48000:", new.take())
set(24000, id)
try await Task.sleep(for: .seconds(4))
print("  4 s after the change to 24000:", new.take())
set(44100, id)
try await Task.sleep(for: .seconds(4))
print("  4 s after the change to 44100:", new.take())
source.stop()
try await Task.sleep(for: .seconds(1))
_ = new.take()
try await Task.sleep(for: .seconds(1))
print("  1 s after the end:", new.take())
talk.terminate()

print("\nOLD: audio engine")
set(48000, id)
try await Task.sleep(for: .seconds(1))
let old = Tally(), engine = AVAudioEngine(), node = engine.inputNode, own = node.outputFormat(forBus: 0)
print("  format:", own)
nonisolated(unsafe) var changes = 0
let watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in changes += 1 }
node.installTap(onBus: 0, bufferSize: 4096, format: own) { buffer, _ in
    let count = Int(buffer.frameLength)
    old.add(count, Loudness(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: count)), "\(Int(buffer.format.sampleRate)) Hz")
}
engine.prepare()
try engine.start()
talk = speak(hole.name)
try await Task.sleep(for: .seconds(4))
print("  4 s of speech at 48000:", old.take(), "running", engine.isRunning, "changes", changes)
set(24000, id)
try await Task.sleep(for: .seconds(4))
print("  4 s after the change to 24000:", old.take(), "running", engine.isRunning, "changes", changes)
talk.terminate()
exit(0)
