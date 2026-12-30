import Cameras
import CameraSimulator
import Combine
import Foundation
import Ingest
import Testing
import Wireless
@testable import Clickstop

/// A camera on Wi-Fi in the app, behind real network connections on this Mac. Nothing it takes may get lost.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2))) struct WirelessCameraTests {
    private let frame = DemoPicture.jpeg(width: 480, phase: 0)

    init() { Storage.defaults.removeObject(forKey: "wirelessCameras") }

    private static func block(_ time: Double) { Thread.sleep(forTimeInterval: time) }

    private func until(_ isDone: () -> Bool, _ place: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<1500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone(), sourceLocation: place)
    }

    /// The tests share a folder, so each one's files have a size of their own.
    private func files(ofSize size: Int) -> [URL] {
        let all = FileManager.default.enumerator(at: Storage.photos, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { $0 as? URL } ?? []
        return all.filter { !$0.lastPathComponent.hasPrefix(".") && (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == size }
    }

    /// Every place in it can be told from the others.
    private func photo(ofSize size: Int) -> Data { Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 8) }) }

    /// Finds the camera and connects to it, as someone does in the window.
    private func connected(_ photo: Data) async throws -> (model: ShootingModel, camera: SimulatedWirelessCamera) {
        let model = ShootingModel(), camera = try SimulatedWirelessCamera(SimulatedCamera(photo: photo, frame: frame))
        if let hog = Double(ProcessInfo.processInfo.environment["HOG"] ?? "") { Task { while !Task.isCancelled { Self.block(hog); try? await Task.sleep(for: .milliseconds(1)) } } }
        model.startDemo(with: camera)
        model.wireless.show(true)
        try await until { model.wireless.cameras.first?.stage == .ready }
        #expect(!model.isConnected)
        model.wireless.connect(try #require(model.wireless.cameras.first).id)
        try await until { model.isConnected }
        return (model, camera)
    }

    @Test func aPhotoArrivesWhole() async throws {
        let photo = photo(ofSize: 2_111_003), (model, _) = try await connected(photo)
        #expect(model.cameraName == "Canon EOS R5" && model.isWireless)
        try await until { model.hasFrame }
        model.pressShutter(autofocus: false)
        try await until { !files(ofSize: photo.count).isEmpty }
        #expect(try files(ofSize: photo.count).map { try Data(contentsOf: $0) } == [photo])
        await model.shutDown()
    }

    @Test func aPhotoThatWasCutOffComesAgain() async throws {
        let photo = photo(ofSize: 3_222_005), (model, camera) = try await connected(photo)
        try await until { model.hasFrame }
        camera.cutPhoto(after: 1_700_000)
        model.pressShutter(autofocus: false)
        try await until { !model.isConnected }
        #expect(files(ofSize: photo.count).isEmpty)
        try await until { !files(ofSize: photo.count).isEmpty }
        #expect(try files(ofSize: photo.count).map { try Data(contentsOf: $0) } == [photo])
        #expect(model.photosOnlyInCamera == 0 && camera.questions == 1)
        await model.shutDown()
    }

    @Test func photosTakenOutOfReachAreFetched() async throws {
        let photo = photo(ofSize: 1_333_007), (model, camera) = try await connected(photo)
        try await until { model.hasFrame }
        camera.setAway(true)
        try await until { model.isSilent }
        try await until { !model.isConnected }
        await camera.camera.shootUnplugged(name: "ALONE001.JPG", taken: CameraClock.now)
        await camera.camera.shootUnplugged(name: "ALONE002.JPG", taken: CameraClock.now)
        camera.setAway(false)
        try await until { files(ofSize: photo.count).count == 2 }
        #expect(!model.isSilent)
        await model.shutDown()
    }

    @Test func theCableTakesOver() async throws {
        let photo = photo(ofSize: 1_444_009), (model, camera) = try await connected(photo)
        try await until { model.hasFrame }
        var stages: Set<String> = []
        let watching = model.wireless.$cameras.sink { $0.forEach { stages.insert("\($0.stage)") } }
        // A photo is on its way while the cable goes in, and so slowly that the search goes on meanwhile.
        camera.setRadio(.init(bytesPerSecond: 300_000))
        model.pressShutter(autofocus: false)
        try await until { !model.isShooting }
        stages = []
        model.plugged("Canon EOS R5", .demo(camera.camera))
        try await until { model.isConnected && !model.isWireless }
        try await until { files(ofSize: photo.count).count == 1 }
        #expect(camera.goodbyes == 1 && model.others.isEmpty)
        // It is found again with the next search, and not called over Wi-Fi while it is on the cable.
        try await until { model.wireless.cameras.first?.stage == .ready }
        try await Task.sleep(for: .seconds(1))
        #expect(model.wireless.cameras.first?.stage == .ready && !model.isWireless && camera.visits == 1)
        // Not even for a moment, while it was on neither.
        #expect(stages.isDisjoint(with: ["calling", "asking"]), "\(stages)")
        watching.cancel()
        await model.shutDown()
    }

    /// The camera announces it only when it is asked for news the last time.
    @Test func aPhotoInTheLastMomentIsNotForgotten() async throws {
        let photo = photo(ofSize: 1_477_013), (model, camera) = try await connected(photo)
        try await until { model.hasFrame }
        await camera.camera.pressButtonAtGoodbye()
        model.plugged("Canon EOS R5", .demo(camera.camera))
        try await until { model.isConnected && !model.isWireless }
        try await until { files(ofSize: photo.count).count == 1 }
        await model.shutDown()
    }

    @Test func disconnectedByHandItStaysAway() async throws {
        let (model, camera) = try await connected(Data(count: 1_555))
        let id = try #require(model.wireless.cameras.first).id
        model.wireless.disconnect(id)
        try await until { !model.isConnected && model.wireless.cameras.first?.stage == .ready }
        #expect(camera.goodbyes == 1)
        #expect(await camera.camera.values[.liveViewOutput] == 1)
        try await Task.sleep(for: .seconds(4))
        #expect(!model.isConnected)
        model.wireless.connect(id)
        try await until { model.isConnected }
        #expect(camera.questions == 1)
        await model.shutDown()
    }

    @Test func aKnownCameraConnectsByItselfTheNextTime() async throws {
        let (first, camera) = try await connected(Data(count: 1_666))
        await first.shutDown()
        let second = ShootingModel()
        second.startDemo(with: camera)
        try await until { second.isConnected }
        #expect(camera.questions == 1)
        await second.shutDown()
    }

    @Test func cancelOnTheCameraIsSaid() async throws {
        let model = ShootingModel(), camera = try SimulatedWirelessCamera(SimulatedCamera(photo: Data([1]), frame: frame), answer: .cancel)
        model.startDemo(with: camera)
        model.wireless.connect(toHost: "127.0.0.1")
        try await until { model.wireless.addressProblem != nil }
        #expect(!model.isConnected && !model.wireless.isTryingAddress)
        await model.shutDown()
    }
}
