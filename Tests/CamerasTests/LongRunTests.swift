import CameraSimulator
import CanonPTP
import Foundation
import Testing
@testable import Cameras

/// A whole day's work without a pause. Other apps have stopped after a few dozen photos.
@Suite struct LongRunTests {
    @Test(arguments: [CaptureDestination.card, .computer])
    func copiesAThousandPhotos(_ destination: CaptureDestination) async throws {
        let count = 1000
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("long run \(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let camera = SimulatedCamera(photo: Data(repeating: 7, count: 5000), frame: Data([2]))
        await camera.setUsesBothCards(true)
        await camera.change(.quality, to: 0x8003_C004)
        let session = CameraSession(transport: camera)
        try await session.open()
        try await session.setDestination(destination)
        // Live view goes on all the time, as in the app.
        try await session.startLiveView()
        let view = Task { while !Task.isCancelled { _ = try await session.liveFrame() } }

        for shot in 1...count {
            let photo = Data("photo \(shot)".utf8) + Data(repeating: UInt8(shot % 251), count: 3000)
            await camera.setPhoto(photo)
            try await session.takePhoto(autofocus: true)
            try await session.pollEvents()
            let objects = await session.takePendingObjects()
            try #require(objects.map(\.fileName) == ["CR3", "JPG"].map { String(format: "DEMO%04d.", shot) + $0 })
            for object in objects {
                let file = try await PhotoStore.save(object, from: session, in: folder, as: object.fileName)
                try await session.confirmStored(object)
                #expect(try Data(contentsOf: file) == photo)
            }
        }
        view.cancel()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2 * count)
        #expect(await camera.held.isEmpty)
        #expect(await session.takePendingObjects().isEmpty)
    }
}
