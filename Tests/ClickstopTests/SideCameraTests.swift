import Cameras
import CameraSimulator
import Foundation
import Testing
@testable import Clickstop

/// A camera beside the one on screen. Nothing it takes may get lost.
@MainActor
@Suite(.serialized) struct SideCameraTests {
    private func until(_ isDone: () -> Bool) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone())
    }

    /// The tests share a folder, so each one's files have a size of their own.
    private func files(ofSize size: Int) -> [URL] {
        let all = FileManager.default.enumerator(at: Storage.photos, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { $0 as? URL } ?? []
        return all.filter { !$0.lastPathComponent.hasPrefix(".") && (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == size }
    }

    private func twoCameras(size: Int) async throws -> (model: ShootingModel, second: SimulatedCamera) {
        let model = ShootingModel(), frame = DemoPicture.jpeg(width: 480, phase: 0)
        model.startDemo(with: SimulatedCamera(photo: Data([1]), frame: frame))
        let second = SimulatedCamera(photo: Data(count: size), frame: frame)
        model.found("Second", .demo(second))
        try await until { model.isConnected && model.others.first?.isReady == true }
        return (model, second)
    }

    @Test func itsMoviesAreCopied() async throws {
        let size = 2_345_671
        let (model, second) = try await twoCameras(size: size)
        await second.setReadDelay(.milliseconds(60))
        let side = try #require(model.others.first)
        try await side.session.startMovie()
        try await side.session.stopMovie()
        try await until { model.moviesToCopy == 1 }
        // The other camera comes on screen meanwhile, and the movie goes on.
        try await until { model.moviePart != nil }
        #expect(model.canSwitchCamera)
        model.use(side)
        try await until { model.cameraName == "Second" && model.moviesToCopy == 0 }
        #expect(files(ofSize: size).map { $0.pathExtension.uppercased() } == ["MP4"])
        await model.shutDown()
    }

    @Test func itsPhotosWaitUntilItIsBack() async throws {
        let size = 3_456_781
        let (model, second) = try await twoCameras(size: size)
        await second.setReadDelay(.milliseconds(200))
        let side = try #require(model.others.first)
        try await side.takePhoto(autofocus: false).value
        try await until { !side.waiting.isEmpty }
        await second.setUnplugged(true)
        try await until { model.others.isEmpty && model.photosOnlyInCamera == 1 }
        #expect(files(ofSize: size).isEmpty)

        await second.setReadDelay(.zero)
        await second.setUnplugged(false)
        model.found("Second", .demo(second))
        try await until { !files(ofSize: size).isEmpty }
        try await until { model.others.first?.waiting.isEmpty == true }
        #expect(files(ofSize: size).count == 1 && model.photosOnlyInCamera == 0)
        await model.shutDown()
    }

    @Test func aPhotoThatIsGoneDoesNotHoldUpTheOthers() async throws {
        let size = 1_234_561
        let (model, second) = try await twoCameras(size: size)
        await second.setReadDelay(.milliseconds(200))
        let side = try #require(model.others.first)
        try await side.takePhoto(autofocus: false).value
        try await until { !side.waiting.isEmpty }
        let handle = try #require(side.waiting.first?.object.handle)
        await second.setUnplugged(true)
        try await until { model.photosOnlyInCamera == 1 }
        // Its number belongs to another photo now, which must not be taken for it.
        await second.rename(handle, to: "OTHER.JPG")
        await second.setUnplugged(false)
        model.found("Second", .demo(second))
        try await until { model.problem?.contains("did not recognize") == true }
        try await until { model.others.first?.waiting.isEmpty == true }
        #expect(files(ofSize: size).isEmpty && model.photosOnlyInCamera == 0)
        await model.shutDown()
    }
}
