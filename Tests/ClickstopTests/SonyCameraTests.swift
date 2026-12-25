import Cameras
import CameraSimulator
import Foundation
import Shoots
import SonyPTP
import Testing
@testable import Clickstop

/// A Sony body like the A5100 keeps no photo on its card, so what the app does with it matters more than with a Canon.
@MainActor
@Suite(.serialized) struct SonyCameraTests {
    private func until(_ isDone: () -> Bool) async throws {
        for _ in 0..<1500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone())
    }

    private func files(in folder: URL) -> [URL] {
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return all.filter { ["JPG", "ARW"].contains($0.pathExtension.uppercased()) && !$0.lastPathComponent.hasPrefix(".") }
    }

    /// With a shoot in a folder of its own.
    private func connected(_ body: SimulatedSony.Body = .a5100) async throws -> (model: ShootingModel, camera: SimulatedSony, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Sony \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = ShootingModel()
        let camera = SimulatedSony(body, photo: DemoPicture.jpeg(width: 1500, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0))
        // Otherwise a test that starts meanwhile would file its photos in here too.
        model.shoots.keepsNothing = true
        model.startShoot(Shoot(name: "Sony", set: "", root: folder))
        model.startDemo(with: camera)
        try await until { model.isConnected && model.hasFrame }
        return (model, camera, folder)
    }

    @Test func photosArriveAndTheCardIsLeftAlone() async throws {
        let (model, camera, folder) = try await connected()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(!model.camera.keepsPhotosOnCard && model.camera.photosLeft == nil && model.rawEnding == "ARW")
        #expect(model.importer.cardlessCamera == "Demo camera" && model.importer.source == nil)
        model.set(.quality, to: SettingValue("RAW + Large Fine"))
        try await until { model.camera.values[.quality]?.name == "RAW + Large Fine" }
        model.takePhoto(autofocus: true)
        try await until { files(in: folder).count == 2 && model.photosNotSaved == 0 }
        // Both files have one name, made from the camera's number.
        #expect(Set(files(in: folder).map { $0.deletingPathExtension().lastPathComponent.suffix(5) }) == ["_0001"])
        #expect(Set(files(in: folder).map { $0.pathExtension }) == ["ARW", "JPG"])
        #expect(await !camera.hasCrashed)
        #expect(await !camera.hasErasedCard)
        await model.shutDown()
    }

    @Test func saysWhyThereIsNoLiveViewAndGoesOnByItself() async throws {
        let (model, camera, folder) = try await connected()
        defer { try? FileManager.default.removeItem(at: folder) }
        await camera.change(.mode, to: 0x8050)
        try await until { model.liveViewFault != nil }
        #expect(model.isConnected && !model.hasFrame)
        #expect(model.liveViewFault == CameraError.noLiveViewInMovieMode.localizedDescription)
        await camera.change(.mode, to: 1)
        try await until { model.hasFrame }
        #expect(model.liveViewFault == nil)
        await model.shutDown()
    }

<<<<<<< HEAD
    @Test func zoomsALensForAsLongAsTheKeyIsHeld() async throws {
        let (model, camera, folder) = try await connected(.lr1)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(model.lensTools.count == 2)
        // A key that repeats must not stop the motor in between.
        for _ in 0..<4 {
            model.zoomLens(.closer)
            try await Task.sleep(for: .milliseconds(60))
        }
        for _ in 0..<500 {
            if await camera.zoomRuns.last == 0 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(await camera.zoomRuns == [1, 0])
        await model.shutDown()
    }

=======
>>>>>>> origin/main
    @Test func aPhotoThatIsHereIsSavedWithoutTheCamera() async throws {
        let (model, camera, folder) = try await connected()
        defer { try? FileManager.default.removeItem(at: folder) }
        for _ in 0..<3 { await camera.pressButton() }
        // One that is still in the camera when the cable comes out is lost, so all have to be on their way.
        for _ in 0..<1500 {
            if await camera.value(.photosWaiting) == 0 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(await camera.value(.photosWaiting) == 0)
        await camera.setUnplugged(true)
        try await until { !model.isConnected }
        try await until { files(in: folder).count == 3 && model.photosNotSaved == 0 }
        // Said once the last photo is not only stored but also shown.
        try await until { !model.status.contains("copied when the camera is back") }
        await model.shutDown()
    }

    /// The disk is full, or its folder is locked.
    @Test func aPhotoThatCannotBeSavedIsKeptForAnotherTry() async throws {
        let (model, _, folder) = try await connected()
        func lock(_ isLocked: Bool) throws { try FileManager.default.setAttributes([.posixPermissions: isLocked ? 0o500 : 0o700], ofItemAtPath: folder.path) }
        defer {
            try? lock(false)
            try? FileManager.default.removeItem(at: folder)
        }
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) { try FileManager.default.removeItem(at: file) }
        try lock(true)
        model.takePhoto(autofocus: true)
        try await until { !model.notCopied.isEmpty }
        #expect(model.notCopied.first?.isOnlyHere == true && model.canCopyAgain)
        // Closing the message must not lose it.
        model.dismissNotCopied()
        #expect(model.notCopied.count == 1)
        try lock(false)
        model.copyAgain()
        try await until { files(in: folder).count == 1 }
        #expect(model.notCopied.isEmpty && model.photosNotSaved == 0)
        await model.shutDown()
    }

    @Test func aNewerBodyKeepsPhotosOnItsCardToo() async throws {
        let (model, camera, folder) = try await connected(.lr1)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(model.camera.keepsPhotosOnCard && model.camera.photosLeft != nil)
        model.takePhoto(autofocus: true)
        try await until { files(in: folder).count == 2 }
        #expect(await camera.card.count == 2)
        await model.shutDown()
    }

    @Test func tellsWhenItIsADisk() {
        #expect(CameraSearch(camera: nil, seconds: 0, isDisk: true, apps: []) == .disk)
        #expect(CameraSearch(camera: "ILCE-5100", seconds: 3, isDisk: true, apps: []) == .opening("ILCE-5100"))
        #expect(CameraSearch.disk.steps.first?.text.contains("PC Remote") == true)
    }
}
