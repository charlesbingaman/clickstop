@testable import Wireless
import CameraSimulator
@testable import CanonPTP
import Foundation
import Testing

/// Each test has a camera of its own behind real sockets on this computer.
@Suite(.timeLimit(.minutes(2)))
struct WirelessTests {
    /// 3 MB in which every place can be told from the others.
    static let photo = Data((0..<(3 << 20)).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 8) })
    static let frame = Data([0xFF, 0xD8, 0xFF, 0xD9])
    let mac = WirelessIdentity(id: WirelessIdentity.newID(), name: "Clickstop")

    func camera(_ answer: SimulatedWirelessCamera.Answer = .ok(after: .zero)) throws -> SimulatedWirelessCamera {
        try SimulatedWirelessCamera(SimulatedCamera(photo: Self.photo, frame: Self.frame), answer: answer)
    }

    func connect(_ camera: SimulatedWirelessCamera, patience: Duration = .seconds(20),
                 onQuestion: @escaping @Sendable () -> Void = {}) async throws -> WirelessTransport {
        try await WirelessTransport.connect(to: camera.address, as: mac, patience: patience, onQuestion: onQuestion)
    }

    /// The handle of a photo that was just taken.
    func shoot(_ session: CameraSession) async throws -> CameraObject {
        try await session.takePhoto(autofocus: false)
        try await session.pollEvents()
        return try #require(await session.takePendingObjects().first)
    }

    func load(_ object: CameraObject, with session: CameraSession) async throws -> Data {
        let parts = Parts()
        try await session.download(object) { parts.add($0) }
        return parts.data
    }

    // MARK: Finding

    @Test func aCameraIsFoundWithItsNameAndSerialNumber() async throws {
        let camera = try camera()
        var found: [NetworkCamera] = []
        for await one in NetworkSearch.cameras(at: camera.address, for: .seconds(1)) { found.append(one) }
        #expect(found == [NetworkCamera(address: camera.address, model: "Canon EOS R5", serial: SimulatedWirelessCamera.serial)])
    }

    @Test func aCameraThatWaitsForAPhoneSaysSo() async throws {
        let camera = try camera()
        camera.setWaitsForPhone(true)
        await #expect(throws: NetworkFault.waitsForPhone) { try await connect(camera) }
    }

    @Test func aPageOnAnotherComputerIsNotRead() {
        let answer = "HTTP/1.1 200 OK\r\nLocation: http://10.0.0.9:49152/upnp/CameraDevDesc.xml\r\nST: urn:schemas-canon-com:service:ICPO-WFTEOSSystemService:1\r\n\r\n"
        #expect(NetworkSearch.Location(answer: answer, from: "10.0.0.8") == nil)
        #expect(NetworkSearch.Location(answer: answer, from: "10.0.0.9")?.port == 49152)
        #expect(NetworkSearch.Location(answer: answer.replacingOccurrences(of: "canon", with: "other"), from: "10.0.0.9") == nil)
    }

    @Test func theNameIsTheSameAsOverTheCable() {
        #expect(NetworkCamera.fullName("EOS R5") == "Canon EOS R5")
        #expect(NetworkCamera.fullName("Canon EOS R5") == "Canon EOS R5")
    }

    // MARK: Pairing

    @Test func theFirstTimeSomeoneMustSayOKAndLaterNobody() async throws {
        let camera = try camera(.ok(after: .milliseconds(1800))), asked = Counter()
        let first = try await connect(camera) { asked.add() }
        #expect(first.model == "Canon EOS R5")
        #expect(first.name == "EOSR5_SIMULATED")
        #expect(asked.value == 1)
        await first.end()
        let second = try await connect(camera) { asked.add() }
        #expect(asked.value == 1)
        #expect(camera.questions == 1)
        await second.end()
    }

    @Test func cancelOnTheCameraIsUnderstood() async throws {
        let camera = try camera(.cancel)
        await #expect(throws: NetworkFault.declined) { try await connect(camera) }
    }

    @Test func aCameraWithAnotherGuestIsBusy() async throws {
        let camera = try camera()
        camera.setBusy(true)
        await #expect(throws: NetworkFault.busy) { try await connect(camera) }
    }

    @Test func waitingForTheOKHasAnEnd() async throws {
        let camera = try camera(.nothing)
        await #expect(throws: NetworkFault.timedOut) { try await connect(camera, patience: .milliseconds(300)) }
    }

    @Test func waitingForTheOKCanBeGivenUp() async throws {
        let camera = try camera(.nothing)
        // Without the cancelling it would wait far past the time limit of these tests. A busy computer can stall for half a minute.
        let attempt = Task { try await connect(camera, patience: .seconds(3600)) }
        try await Task.sleep(for: .milliseconds(600))
        attempt.cancel()
        await #expect(throws: CancellationError.self) { try await attempt.value }
    }

    @Test func anAddressWithoutACameraFailsWithWords() async throws {
        let address = CameraAddress(host: "127.0.0.1", port: 1, searchPort: 1)
        await #expect(throws: NetworkFault.refused) { try await WirelessTransport.connect(to: address, as: mac) }
    }

    // MARK: Working

    @Test func aSessionWorksAsOverTheCable() async throws {
        let camera = try camera(), session = CameraSession(transport: try await connect(camera))
        try await session.open()
        #expect(await camera.camera.remoteMode == 1)
        try await session.startLiveView()
        #expect(try await session.liveFrame()?.jpeg == Self.frame)
        #expect(try await load(try await shoot(session), with: session) == Self.photo)
        await session.close()
        // The camera's own screen is on again, and it is free for the next one.
        #expect(await camera.camera.values[.liveViewOutput] == 1)
        #expect(camera.goodbyes == 1)
        try await until { !camera.isConnected }
    }

    @Test func aBodyThatWantsAnotherRemoteModeGetsIt() async throws {
        let camera = try camera(), session = CameraSession(transport: try await connect(camera))
        await camera.camera.fail(CanonOperation.setRemoteMode, with: [0x2002])
        try await session.open()
        #expect(await camera.camera.remoteMode == 5)
        await session.close()
    }

    @Test func manyTasksTakeTurns() async throws {
        let camera = try camera(), session = CameraSession(transport: try await connect(camera))
        try await session.open()
        try await session.startLiveView()
        let object = try await shoot(session)
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<3 { group.addTask { try await load(object, with: session) == Self.photo } }
            for _ in 0..<20 { group.addTask { try await session.liveFrame()?.jpeg == Self.frame } }
            for _ in 0..<20 { group.addTask { try await session.pollEvents(); return true } }
            for try await isRight in group { #expect(isRight) }
        }
        await session.close()
    }

    @Test func aPingIsAnswered() async throws {
        let camera = try camera(), transport = try await connect(camera)
        try await until { camera.isConnected }
        camera.ping()
        try await until { camera.pongs == 1 }
        await transport.end()
    }

    // MARK: Trouble

    @Test func aCameraThatIsTurnedOffIsNoticedAtOnce() async throws {
        let camera = try camera(), transport = try await connect(camera), session = CameraSession(transport: transport)
        try await session.open()
        let silent = Counter()
        transport.onSilence = { if $0 { silent.add() } }
        camera.drop()
        let fault = await #expect(throws: CameraError.self) { while true { try await session.pollEvents() } }
        #expect(CameraError.isLinkLost(try #require(fault)))
        #expect(silent.value == 0, "It is known without waiting for an answer")
    }

    @Test func halfAPhotoIsNeverTakenForAWholeOne() async throws {
        let camera = try camera(), session = CameraSession(transport: try await connect(camera))
        try await session.open()
        let object = try await shoot(session)
        camera.cutPhoto(after: 700_000)
        let fault = await #expect(throws: CameraError.self) { try await load(object, with: session) }
        #expect(CameraError.isLinkLost(try #require(fault)))
    }

    @Test func missingBytesAreNoticed() async throws {
        let camera = try camera(), session = CameraSession(transport: try await connect(camera))
        try await session.open()
        let object = try await shoot(session)
        camera.loseBytesOfNextAnswer(5)
        let fault = await #expect(throws: CameraError.self) { try await load(object, with: session) }
        #expect(CameraError.isLinkLost(try #require(fault)))
    }

    @Test func aPhotoIsWholeAfterANewConnection() async throws {
        let camera = try camera(), first = CameraSession(transport: try await connect(camera))
        try await first.open()
        let object = try await shoot(first)
        camera.cutPhoto(after: 1_500_000)
        _ = try? await load(object, with: first)
        try await until { !camera.isConnected }
        let second = CameraSession(transport: try await connect(camera), following: first)
        try await second.open()
        #expect(try await second.stillHas(object))
        #expect(try await load(object, with: second) == Self.photo)
        await second.close()
    }

    @Test func aSlowConnectionStillBringsTheWholePhoto() async throws {
        let camera = try camera(), session = CameraSession(transport: try await connect(camera))
        try await session.open()
        let object = try await shoot(session)
        camera.setRadio(.init(bytesPerSecond: 1_500_000, delay: .milliseconds(20)))
        let start = ContinuousClock.now
        #expect(try await load(object, with: session) == Self.photo)
        #expect(.now - start > .seconds(1.5))
        await session.close()
    }

    @Test func aCameraOutOfReachIsNoticed() async throws {
        let camera = try camera(), transport = try await connect(camera), session = CameraSession(transport: transport)
        try await session.open()
        let silent = Counter()
        transport.onSilence = { if $0 { silent.add() } }
        camera.setAway(true)
        let start = ContinuousClock.now
        let fault = await #expect(throws: CameraError.self) { try await session.pollEvents() }
        #expect(CameraError.isLinkLost(try #require(fault)))
        #expect(.now - start < .seconds(60))
        #expect(silent.value == 1)
        camera.setAway(false)
        let next = CameraSession(transport: try await connect(camera), following: session)
        try await next.open()
        await next.close()
    }

    @Test func aCameraThatGoesOutOfReachInTheMiddleOfAPhotoIsNoticed() async throws {
        let camera = try camera(), transport = try await connect(camera), session = CameraSession(transport: transport)
        try await session.open()
        let object = try await shoot(session), silent = Counter()
        transport.onSilence = { if $0 { silent.add() } }
        camera.setRadio(.init(bytesPerSecond: 1_000_000))
        let copy = Task { try await load(object, with: session) }
        try await Task.sleep(for: .milliseconds(700))
        camera.setAway(true)
        try await Task.sleep(for: .seconds(2.5))
        #expect(silent.value == 1)
        let fault = await #expect(throws: CameraError.self) { try await copy.value }
        #expect(CameraError.isLinkLost(try #require(fault)))
        camera.setAway(false)
    }

    @Test func aShortPauseInAPhotoDoesNotEndIt() async throws {
        let camera = try camera(), transport = try await connect(camera), session = CameraSession(transport: transport)
        try await session.open()
        let object = try await shoot(session), silent = Counter(), back = Counter()
        transport.onSilence = { $0 ? silent.add() : back.add() }
        camera.setRadio(.init(bytesPerSecond: 1_500_000))
        let copy = Task { try await load(object, with: session) }
        try await Task.sleep(for: .milliseconds(700))
        camera.pause(true)
        try await Task.sleep(for: .seconds(3))
        camera.pause(false)
        #expect(try await copy.value == Self.photo)
        #expect(silent.value == 1 && back.value == 1)
        await session.close()
    }

    @Test func nothingIsSentAfterTheConnectionIsLost() async throws {
        let camera = try camera(), session = CameraSession(transport: try await connect(camera))
        try await session.open()
        camera.drop()
        try await Task.sleep(for: .milliseconds(200))
        let calls = await camera.camera.calls.count
        await #expect(throws: CameraError.self) { try await session.takePhoto(autofocus: false) }
        #expect(await camera.camera.calls.count == calls)
    }

    @Test func aThousandCommandsInARow() async throws {
        let camera = try camera(), transport = try await connect(camera)
        for number in 0..<1000 {
            let reply = try await transport.send(PTPOperation.getDeviceInfo, [UInt32(number)], payload: nil)
            #expect(reply.code == PTPResponse.ok)
        }
        await transport.end()
    }

    // MARK: Helpers

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func add() { lock.withLock { count += 1 } }
    }

    final class Parts: @unchecked Sendable {
        private(set) var data = Data()
        func add(_ part: Data) { data.append(part) }
    }

    func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<200 where !(await condition()) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await condition())
    }
}
