import Assist
import AVFoundation
import Cameras
import CameraSimulator
import Combine
import Foundation
import Testing
@testable import Clickstop

/// The whole way from a voice to the simulated camera, with the speech recognition of this Mac, which GitHub's Macs do not have:
/// `TRY_SOUND=1 swift test --filter VoiceSound`. No microphone is opened. `say` writes into a file, and the app's own answers go
/// into the simulated microphone, so nothing is heard in the room.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["TRY_SOUND"] != nil)) struct VoiceSoundTests {
    /// What happened, in seconds since it began to listen.
    @MainActor
    private final class Course {
        let model = ShootingModel()
        let camera = SimulatedCamera(photo: DemoPicture.jpeg(width: 480, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0))
        var answers: [(time: Double, words: String, isDone: Bool)] = []
        var speeches: [(start: Double, end: Double)] = []
        /// What the Mac understood, each time that it had more to say.
        var heard: [(time: Double, words: String)] = []
        /// When each sentence of the voice ends.
        var ends: [Double] = []
        var began = ContinuousClock.now
        private var following: Set<AnyCancellable> = []

        var now: Double { (ContinuousClock.now - began) / .seconds(1) }

        func follow() {
            model.voice.$answer.dropFirst().sink { [weak self] answer in
                MainActor.assumeIsolated { if let self, let answer { self.answers.append((self.now, answer.words, answer.isDone)) } }
            }.store(in: &following)
            model.voice.$talk.dropFirst().sink { [weak self] talk in
                MainActor.assumeIsolated { if let self, !talk.isEmpty { self.heard.append((self.now, talk)) } }
            }.store(in: &following)
        }

        func tell(_ title: String) {
            func words(_ time: Double) -> String { String(format: "%6.2f s", time) }
            let lines = ends.map { ($0, "the voice ends a sentence") } + heard.map { ($0.time, "    heard: \($0.words)") } + answers.map { ($0.time, "\($0.isDone ? "done" : "NOT DONE"): \($0.words)") } + speeches.flatMap { [($0.start, "the app speaks"), ($0.end, "the app is silent")] }
            print("--- \(title)")
            for line in lines.sorted(by: { $0.0 < $1.0 }) { print(words(line.0), line.1) }
        }
    }

    private struct Trouble: Error { let words: String }

    /// Each sentence, and how long the room is quiet after it.
    private func sound(_ sentences: [(String, Double)], in folder: URL) throws -> (file: URL, ends: [Double]) {
        var samples: [Float] = [], rate = 22_050.0, ends: [Double] = []
        samples += Array(repeating: 0, count: Int(rate))
        for (index, (words, pause)) in sentences.enumerated() {
            let file = folder.appendingPathComponent("\(index).wav"), say = Process()
            say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            say.arguments = ["-v", ProcessInfo.processInfo.environment["TRY_VOICE"] ?? "Samantha", "-o", file.path, "--data-format=LEF32@22050", words]
            try say.run()
            say.waitUntilExit()
            let audio = try AVAudioFile(forReading: file)
            rate = audio.processingFormat.sampleRate
            guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)) else { throw Trouble(words: "No sound") }
            try audio.read(into: buffer)
            guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { throw Trouble(words: "No sound") }
            var spoken = Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
            // The file goes on a little after the last word.
            while let last = spoken.last, abs(last) < 0.01 { spoken.removeLast() }
            samples += spoken
            ends.append(Double(samples.count) / rate)
            samples += Array(repeating: 0, count: Int(pause * rate))
        }
        let whole = folder.appendingPathComponent("whole.caf")
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { throw Trouble(words: "No sound") }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        try AVAudioFile(forWriting: whole, settings: format.settings).write(from: buffer)
        return (whole, ends)
    }

    private func listen(to sentences: [(String, Double)], answer: VoiceControl.Choices.Answer, shutter: Duration = .zero, _ prepare: (ShootingModel) async throws -> Void = { _ in }) async throws -> Course {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Clickstop voice \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            DemoVoice.shared = nil
            try? FileManager.default.removeItem(at: folder)
        }
        let (file, ends) = try sound(sentences, in: folder)
        DemoVoice.shared = DemoVoice(file: file)
        let course = Course(), model = course.model, voice = model.voice
        course.ends = ends
        await course.camera.setShutterDelay(shutter)
        model.startDemo(with: course.camera)
        voice.model = model
        for _ in 0..<500 where !model.hasFrame || model.camera.choices.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await prepare(model)
        voice.choices.needsName = true
        voice.choices.answer = answer
        course.follow()
        voice.start()
        for _ in 0..<1500 where voice.state != .listening {
            if case .failed(let reason) = voice.state { throw Trouble(words: reason) }
            try await Task.sleep(for: .milliseconds(10))
        }
        course.began = .now
        var isSpeaking = false
        while course.now < (ends.last ?? 0) + (sentences.last?.1 ?? 0) {
            if voice.speaker.isSpeaking != isSpeaking {
                isSpeaking.toggle()
                if isSpeaking { course.speeches.append((course.now, course.now)) } else { course.speeches[course.speeches.count - 1].end = course.now }
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(voice.state == .listening)
        voice.stop()
        return course
    }

    private func names(_ model: ShootingModel, _ settings: CameraSetting...) -> [String] { settings.map { model.value(of: $0)?.name ?? "nothing" } }

    /// "Compare" was once carried out again and again, because the app obeyed its own answer. Each of these is an order when it comes back.
    @Test func neverObeysItself() async throws {
        let course = try await listen(to: [("Camera, four stars.", 7), ("Camera, compare.", 7), ("Camera, brighter.", 7), ("Camera, ISO 400.", 7), ("Camera, five stars.", 12)], answer: .voice) { model in
            _ = await VoiceOrders(model: model, voice: model.voice).carryOut([.shoot, .shoot])
            for _ in 0..<500 where model.desk.items.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        }
        course.tell("answers aloud")
        #expect(course.answers.count == 5 && course.answers.allSatisfy(\.isDone))
        #expect(course.speeches.count >= 3)
        #expect(names(course.model, .iso).first?.contains("400") == true)
    }

    /// The photographer's own example. The voice reads "1/100th" as something else, so it is written as it is said.
    @Test(arguments: [VoiceControl.Choices.Answer.none, .voice]) func setsThreeValuesAtOnce(_ answer: VoiceControl.Choices.Answer) async throws {
        let course = try await listen(to: [("Camera, manual mode.", 5), ("Camera, f two point eight, I S O four hundred, one one hundredth of a second.", 9)], answer: answer)
        course.tell("three values, answer: \(answer.rawValue)")
        if let last = course.answers.last { #expect(last.time < course.ends[1] + 2, "Nobody waits longer than that") }
        #expect(names(course.model, .aperture, .shutterSpeed) == ["f/2.8", "1/100"])
        #expect(names(course.model, .iso).first?.contains("400") == true)
        #expect(course.answers.count == 2 && course.answers.allSatisfy(\.isDone))
        #expect(course.speeches.count == (answer == .voice ? 2 : 0))
    }

    /// A breath between the values, and one within a value. The app must not end the sentence, and not talk into it.
    @Test(arguments: [1.0, 1.6, 2.2], [VoiceControl.Choices.Answer.none, .voice]) func waitsForWhoeverHesitates(_ breath: Double, _ answer: VoiceControl.Choices.Answer) async throws {
        let course = try await listen(to: [
            ("Camera, manual mode.", 5), ("Camera, f two point eight,", breath), ("I S O four hundred,", breath), ("one one hundredth of a second.", 7), ("Camera, I S O", breath), ("eight hundred.", 7), ("Camera, f", breath), ("eight.", 7),
        ], answer: answer)
        course.tell("a breath of \(breath) s, answer: \(answer.rawValue)")
        #expect(course.answers.contains { $0.words.contains("ISO 400") }, "Nothing is lost after a breath")
        #expect(course.answers.filter { !$0.isDone }.isEmpty)
        #expect(names(course.model, .aperture, .shutterSpeed) == ["f/8", "1/100"])
        #expect(names(course.model, .iso).first?.contains("800") == true)
    }

    /// Without the name, while the camera takes one photo after the other.
    @Test func isStoppedAtOnce() async throws {
        let course = try await listen(to: [("Camera, take twenty photos.", 3), ("Stop.", 6), ("Camera, ISO 100.", 6)], answer: .voice, shutter: .milliseconds(400))
        let photos = await course.camera.exposures.map { ($0.time - course.began) / .seconds(1) }
        course.tell("stop, after \(photos.count) photos, the last one at \(photos.last ?? 0) s")
        #expect((2...12).contains(photos.count) && (photos.last ?? 99) < course.ends[1] + 1.8)
        #expect(course.answers.contains { $0.words == "Stopped" })
        // Afterwards it listens as before.
        #expect(names(course.model, .iso).first?.contains("100") == true)
    }

    /// Several things in one breath, and words that no list has.
    @Test func understandsFreeSpeech() async throws {
        let course = try await listen(to: [
            ("Camera, aperture priority, open up one stop, and then take two photos.", 8),
            ("Camera, could you make it a little brighter and warmer please?", 8),
            ("Camera, the background should be blurrier.", 8),
            ("Could you hand me the spoon? The camera is really heavy today.", 8),
        ], answer: .none)
        course.tell("free speech")
        #expect(names(course.model, .mode) == ["Av"])
        #expect(course.model.desk.items.count == 2)
    }
}
