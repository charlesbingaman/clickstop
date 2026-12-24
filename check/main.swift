import Assist
import AVFoundation
import CoreAudio
import Combine
import Foundation
import Speech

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



/// Pieces, loudness and the longest wait between two pieces, and the sound itself for the speech recognition.
final class Ear: @unchecked Sendable {
    let lock = NSLock()
    var pieces = 0, seconds = 0.0, loudest = -120.0, kinds: [String] = [], last = ProcessInfo.processInfo.systemUptime, wait = 0.0
    var pass: ((AVAudioPCMBuffer) -> Void)?
    func hear(_ moment: SoundMoment) {
        lock.withLock {
            let now = ProcessInfo.processInfo.systemUptime
            (wait, last) = (max(wait, now - last), now)
            pieces += 1; seconds += moment.length; loudest = max(loudest, moment.loudness.decibels)
            if kinds.last != moment.kind { kinds.append(moment.kind) }
            pass?(moment.sound)
        }
    }
    func take() -> String { lock.withLock { defer { (pieces, seconds, loudest, wait) = (0, 0, -120, 0); kinds = kinds.suffix(1) }; return "\(pieces) pieces, \(String(format: "%.2f", seconds)) s of sound, loudest \(Int(loudest)) dB, longest wait \(Int(wait * 1000)) ms, \(kinds)" } }
}
let ear = Ear()
@available(macOS 26, *) func listen() async -> (Task<Void, Never>, AVAudioFormat)? {
    print("speech recognition here:", SpeechTranscriber.isAvailable)
    guard SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { return nil }
    do {
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) { try await request.downloadAndInstall() }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return nil }
        let analyzer = SpeechAnalyzer(modules: [transcriber]), (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.prepareToAnalyze(in: format)
        try await analyzer.start(inputSequence: stream)
        ear.pass = { if $0.frameLength > 0 { input.yield(AnalyzerInput(buffer: $0)) } }
        return (Task {
            do { for try await result in transcriber.results where result.isFinal { print("    heard:", String(result.text.characters)) } } catch { print("    speech:", error) }
            _ = analyzer
        }, format)
    } catch { print("speech:", error); return nil }
}
var format = wanted
if #available(macOS 26, *), let (_, own) = await listen() { format = own; print("speech format:", own) }

var source: MicrophoneSource? = try MicrophoneSource(hole, format: format) { ear.hear($0) }
let talk = speak(hole.name)
try source?.start()
try await Task.sleep(for: .seconds(4))
print("4 s at 48000:", ear.take())
for new in [24000.0, 44100, 16000, 48000] {
    set(new, id)
    try await Task.sleep(for: .seconds(6))
    print("6 s after \(Int(new)):", ear.take())
}
print("is there:", source!.isThere)
source?.stop()
_ = ear.take()
try await Task.sleep(for: .seconds(1))
print("1 s after stop:", ear.take())
for _ in 1...5 {
    source = try MicrophoneSource(hole, format: format) { ear.hear($0) }
    try source?.start()
    try await Task.sleep(for: .milliseconds(200))
    source?.stop()
}
source = nil
_ = ear.take()
try await Task.sleep(for: .seconds(1))
print("1 s after five short ones:", ear.take())

// A second listener, as when a call is on at the same time.
let first = try MicrophoneSource(hole, format: format) { _ in }
try first.start()
source = try MicrophoneSource(hole, format: format) { ear.hear($0) }
try source?.start()
_ = ear.take()
try await Task.sleep(for: .seconds(2))
print("2 s beside another listener:", ear.take())
first.stop()

// The sound system starts again: every device goes, and comes back under a new number.
print("\nThe sound system starts again")
var looks = 0
let watching = microphones.looked.sink { looks += 1 }
let kill = Process()
kill.executableURL = URL(fileURLWithPath: "/usr/bin/sudo"); kill.arguments = ["killall", "coreaudiod"]
try kill.run(); kill.waitUntilExit()
for _ in 1...6 {
    try await Task.sleep(for: .seconds(1))
    print("  looks \(looks), there \(source!.isThere), usual \(microphones.usual?.name ?? "none"), number \(device(hole.id)) (was \(id)),", ear.take())
}
talk.terminate()
let again = speak(hole.name)
source?.stop()
source = try MicrophoneSource(hole, format: format) { ear.hear($0) }
try source?.start()
_ = ear.take()
try await Task.sleep(for: .seconds(3))
print("3 s after connecting again:", ear.take())
again.terminate()
source?.stop()
withExtendedLifetime(watching) {}
exit(0)
