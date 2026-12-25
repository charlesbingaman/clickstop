import Assist
import Cameras
import CameraSimulator
import Foundation
import Shoots
import Testing
@testable import Clickstop

/// From a sentence to the simulated camera. No microphone is opened, and nothing is said aloud.
@MainActor
@Suite(.serialized) struct VoiceOrdersTests {
    private func until(_ isDone: () -> Bool, place: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone(), sourceLocation: place)
    }

    private func model(_ camera: SimulatedCamera? = nil) async throws -> ShootingModel {
        let model = ShootingModel()
        model.startDemo(with: camera ?? SimulatedCamera(photo: DemoPicture.jpeg(width: 480, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        // The app does that when it starts.
        model.voice.model = model
        try await until { model.hasFrame && !model.camera.choices.isEmpty }
        return model
    }

    private func say(_ text: String, to model: ShootingModel) async -> VoiceReport {
        await VoiceOrders(model: model, voice: model.voice).carryOut(SpokenCommand.order(text).commands)
    }

    private func names(_ model: ShootingModel, _ settings: CameraSetting...) -> [String] { settings.map { model.camera.values[$0]?.name ?? "nothing" } }

    @Test func setsThreeValuesAtOnce() async throws {
        let model = try await model()
        #expect(await say("manual mode", to: model).problems.isEmpty)
        let report = await say("f2.8 iso400 1/100th of a second", to: model)
        #expect(names(model, .aperture, .iso, .shutterSpeed) == ["f/2.8", "ISO 400", "1/100"] || names(model, .aperture, .iso, .shutterSpeed) == ["f/2.8", "400", "1/100"])
        #expect(report.problems.isEmpty && report.done.count == 3 && report.spoken.count == 3 && !report.isObvious, "\(report)")
        // "Undo that" takes back the whole sentence.
        _ = await say("f8, ISO 100", to: model)
        #expect(names(model, .aperture) == ["f/8"])
        #expect(await say("undo that", to: model).problems.isEmpty)
        try await until { model.camera.values[.aperture]?.name == "f/2.8" && model.camera.values[.iso]?.amount == 400 }
    }

    /// What the camera chooses itself is named, and the rest is done.
    @Test func saysWhatCannotBeDone() async throws {
        let model = try await model()
        let report = await say("aperture priority, f 5.6, 1/100, and take a photo", to: model)
        #expect(names(model, .mode, .aperture) == ["Av", "f/5.6"])
        #expect(report.problems.count == 1 && report.problems.first?.contains("Shutter") == true, "\(report)")
        #expect(report.done.last == "Photo")
        let far = await say("f 22", to: model)
        #expect(far.done.isEmpty && far.problems.count == 1, "\(far)")
        #expect(names(model, .aperture) == ["f/5.6"])
    }

    /// Each photo is taken with the values that were said before it.
    @Test func keepsTheOrder() async throws {
        let model = try await model(), before = model.desk.items.count
        _ = await say("manual mode", to: model)
        let report = await say("f8, take a photo, then f4, take two photos", to: model)
        #expect(report.done == ["Aperture f/8", "Photo", "Aperture f/4", "2 photos"], "\(report)")
        #expect(names(model, .aperture) == ["f/4"])
        try await until { model.desk.items.count >= before + 3 }
        #expect(model.desk.items.count == before + 3)
    }

    /// Said twice, it is still so. A button would take it away.
    @Test func repeatsNothingByAccident() async throws {
        let model = try await model()
        _ = await say("take two photos", to: model)
        try await until { model.desk.items.count >= 2 && !model.hasPhotosOnTheWay }
        for _ in 0..<2 {
            #expect(await say("compare", to: model).isObvious)
            #expect(model.desk.isComparing)
        }
        _ = await say("stop comparing", to: model)
        #expect(!model.desk.isComparing)
        let photo = try #require(model.desk.current?.id)
        for _ in 0..<2 {
            _ = await say("four stars", to: model)
            #expect(model.marks[photo].stars == 4)
            model.desk.show(photo)
        }
    }

    /// The whole way of a sentence, and "stop" while the camera works.
    @Test func stopsAtOnce() async throws {
        let camera = SimulatedCamera(photo: DemoPicture.jpeg(width: 480, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0))
        // Slow enough that a busy Mac cannot finish all twenty before the word is said.
        await camera.setShutterDelay(.seconds(1))
        let model = try await model(camera), voice = model.voice, before = voice.choices
        defer { voice.choices = before }
        voice.choices.answer = .none
        voice.choices.needsName = true
        func words(_ text: String, at start: Double) -> [HeardWord] { text.split(separator: " ").enumerated().map { HeardWord(String($1), start + Double($0) * 0.3, start + Double($0) * 0.3 + 0.25) } }
        voice.hear(words("Camera, take twenty photos", at: 0), true)
        // The photos arrive later than they are taken, so the camera itself is asked.
        for _ in 0..<2000 where await camera.exposures.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        voice.hear(words("stop", at: 3), false)
        #expect(voice.answer?.words == "Stopped")
        let atTheWord = await camera.exposures.count
        try await until { !model.isShooting && !model.hasPhotosOnTheWay }
        let taken = await camera.exposures.count
        try await Task.sleep(for: .milliseconds(1500))
        // One may have been on its way when the word was said.
        #expect(await camera.exposures.count == taken && taken < 20 && (atTheWord...atTheWord + 1).contains(taken), "\(taken) photos, \(atTheWord) at the word")
        #expect(!voice.interrupt())

        voice.hear(words("Camera, ISO 400, banana split", at: 10), true)
        try await until { voice.answer?.words.contains("banana") == true }
        #expect(voice.answer?.words.contains("ISO") == true && voice.answer?.isDone == false)
    }
}
