import Cameras
import CameraSimulator
import CanonPTP
import Foundation
import Testing
@testable import Clickstop

/// What must hold on a bad day: nothing gets lost, and nothing goes unsaid.
@MainActor
@Suite(.serialized) struct PhotoSafetyTests {
    private func until(_ isDone: () -> Bool) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone())
    }

    private func files(ofSize size: Int) -> Int {
        let all = FileManager.default.enumerator(at: Storage.photos, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { $0 as? URL } ?? []
        return all.count { !$0.lastPathComponent.hasPrefix(".") && (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == size }
    }

    private func connected(photoSize: Int) async throws -> (model: ShootingModel, camera: SimulatedCamera) {
        let model = ShootingModel(), camera = SimulatedCamera(photo: Data(count: photoSize), frame: DemoPicture.jpeg(width: 480, phase: 0))
        model.startDemo(with: camera)
        try await until { model.isConnected && model.hasFrame }
        return (model, camera)
    }

    @Test func aPhotoThatWasNotCopiedIsNotForgottenWithTheNextOne() async throws {
        let size = 1_112_227
        let (model, camera) = try await connected(photoSize: size)
        await camera.fail(CanonOperation.getPartialObject, with: Array(repeating: 0x2002, count: 3))
        model.takePhoto(autofocus: false)
        try await until { !model.notCopied.isEmpty }
        #expect(model.problem?.contains("still on the memory card") == true)
        try await until { !model.isShooting }
        model.takePhoto(autofocus: false)
        try await until { files(ofSize: size) == 1 }
        #expect(model.notCopied.count == 1)
        // An import brings it over.
        let missing = try #require(model.notCopied.first)
        model.isOnMacNow(missing.name, missing.size)
        #expect(model.notCopied.isEmpty)
        await model.shutDown()
    }

    @Test func anotherTryBringsThePhotoIntoItsShoot() async throws {
        let size = 1_112_239
        let (model, camera) = try await connected(photoSize: size)
        await camera.fail(CanonOperation.getPartialObject, with: Array(repeating: 0x2002, count: 3))
        model.takePhoto(autofocus: false)
        try await until { !model.notCopied.isEmpty }
        #expect(model.canCopyAgain && model.isAboutCopy && files(ofSize: size) == 0)
        model.report("Something else")
        #expect(!model.isAboutCopy && model.canCopyAgain, "Another message offers no copy")
        model.copyAgain()
        #expect(model.notCopied.isEmpty && model.problem == nil)
        try await until { model.desk.items.count == 1 }
        #expect(files(ofSize: size) == 1 && model.photosNotSaved == 0)
        await model.shutDown()
    }

    @Test func quittingWaitsForEveryPhoto() async throws {
        let size = 2_112_229
        let (model, camera) = try await connected(photoSize: size)
        await camera.setReadDelay(.milliseconds(150))
        for _ in 0..<4 {
            try await until { !model.isShooting }
            model.takePhoto(autofocus: false)
        }
        try await until { model.photosNotSaved > 0 }
        await model.saveLastPhotos()
        #expect(model.photosNotSaved == 0 && files(ofSize: size) == 4)
        model.stay()
        #expect(model.finishing == nil)
        await model.shutDown()
    }

    @Test func aPhotoFromTheLastMomentIsCopiedOnceTheCableIsBack() async throws {
        let size = 1_512_233
        let (model, camera) = try await connected(photoSize: size)
        await camera.setReadDelay(.milliseconds(300))
        model.takePhoto(autofocus: false)
        try await until { model.photosNotSaved == 1 }
        await camera.setUnplugged(true)
        try await until { !model.isConnected }
        #expect(model.photosOnlyInCamera == 1 && files(ofSize: size) == 0)
        await camera.setUnplugged(false)
        // The file is on the disk a moment before the model hears of it.
        try await until { model.photosNotSaved == 0 }
        #expect(files(ofSize: size) == 1 && model.notCopied.isEmpty)
        await model.shutDown()
    }
}
