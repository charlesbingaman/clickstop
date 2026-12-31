import CameraSimulator
@testable import Cameras
import Foundation
import Testing
@testable import CanonPTP

private func bytes(_ hex: String) -> Data {
    Data(hex.split(whereSeparator: \.isWhitespace).map { UInt8($0, radix: 16)! })
}

private func makeCamera(photoSize: Int = 2_500_000) -> SimulatedCamera {
    SimulatedCamera(photo: Data((0..<photoSize).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) }),
                    frame: Data([0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]))
}

private func openSession(_ camera: SimulatedCamera) async throws -> CameraSession {
    let session = CameraSession(transport: camera)
    try await session.open()
    return session
}

@Suite struct ProtocolTests {
    @Test func commandLayout() {
        #expect(PTPContainer.command(0x9128, transaction: 7, [2, 1])
            == bytes("14 00 00 00 01 00 28 91 07 00 00 00 02 00 00 00 01 00 00 00"))
    }

    @Test func responseIsRecognisedOnlyWhenExact() {
        let ok = bytes("10 00 00 00 03 00 01 20 07 00 00 00 05 00 00 00")
        #expect(PTPContainer.response(ok)?.code == 0x2001)
        #expect(PTPContainer.response(ok)?.parameters == [5])
        #expect(PTPContainer.response((Data([9]) + ok).dropFirst())?.code == 0x2001)
        #expect(PTPContainer.response(ok.dropLast()) == nil)
        #expect(PTPContainer.response(Data()) == nil)
    }

    /// The example record that libgphoto2 documents from an R5 Mark II. Its comment
    /// elides part of the name, which is filled in here from the stated file name.
    @Test func longFileNameRecord() {
        let record = bytes("""
            4b 00 00 00 b6 c1 00 00 a2 4a 38 a3 01 00 02 00 01 38 00 00 00 00 00 00 20 00 00 00 63 68 2d 01
            00 00 00 00 00 00 38 a3 a0 4a 38 a3 ae af 05 6b 0d 5f 00 4b 00 38 00 41 00 30 00 35 00 39 00 37
            00 2e 00 4a 00 50 00 47 00 00 00
            """)
        #expect(CanonEvent.parse(record) == [.objectReady(CameraObject(
            handle: 0xA338_4AA2, format: 0x3801, size: 0x012D_6863, name: "_K8A0597.JPG", isHeldForHost: false))])
    }

    @Test func damagedEventsDoNotCrash() async throws {
        let camera = makeCamera(photoSize: 10)
        _ = try await camera.send(CanonOperation.setEventMode, [1], payload: nil)
        _ = try await camera.send(CanonOperation.releaseOn, [2, 0], payload: nil)
        let good = try await camera.send(CanonOperation.getEvents, [], payload: nil).data
        let expected = CanonEvent.parse(good)
        #expect(expected.count > 10)
        for length in 0..<good.count {
            #expect(expected.starts(with: CanonEvent.parse(good.prefix(length))))
        }
        for position in good.indices {
            var broken = good
            broken[position] = 0xFF
            _ = CanonEvent.parse(broken)
            _ = LiveView.frame(in: broken, sensor: CGSize(width: 100, height: 100))
        }
    }

    @Test func values() {
        func name(_ code: UInt32, _ property: CanonProperty) -> String { CanonValue.value(code, of: property).name }
        #expect(name(0x70, .shutterSpeed) == "1/125")
        #expect([3, 0, 2].map { name($0, .shutterType) } == ["Electronic", "Elec. 1st Curtain", "Mechanical"] && name(1, .shutterType) == "Type 1")
        #expect(CanonValue.isNamed(2, of: .shutterType) && !CanonValue.isNamed(1, of: .shutterType) && CanonValue.isNamed(0x10303, of: .autoLighting))
        #expect(CanonValue.value(0x70, of: .shutterSpeed).amount == 1.0 / 125)
        #expect(CanonValue.value(0x38, of: .shutterSpeed) == SettingValue("1\""))
        #expect(CanonValue.value(0x35, of: .shutterSpeed).amount == 1.3)
        #expect(name(0x20, .aperture) == "f/2.8")
        #expect(name(0x48, .iso) == "100")
        #expect(name(0, .iso) == "Auto")
        #expect(name(0x0B, .exposureCompensation) == "+1.3")
        #expect(name(0xFD, .exposureCompensation) == "-0.3")
        #expect(name(0xF8, .exposureCompensation) == "-1.0")
        // Two codes mean 20 seconds. The camera's own choice decides.
        #expect(CanonValue.code(for: SettingValue("20\""), of: .shutterSpeed, offered: [0x10, 0x15]) == 0x15)
        #expect(CanonValue.code(for: SettingValue("Cloudy"), of: .whiteBalance, offered: []) == 2)
        #expect(CanonValue.code(for: SettingValue("1/3"), of: .shutterSpeed, offered: [0x10]) == nil)
    }

    @Test func fullStops() {
        func full(_ codes: [UInt32], _ property: CanonProperty, _ setting: CameraSetting) -> [String] {
            codes.map { CanonValue.value($0, of: property) }.filter { $0.isFullStop(in: setting) }.map(\.name)
        }
        #expect(full([0x68, 0x6B, 0x6D, 0x70, 0x73, 0x75, 0x78], .shutterSpeed, .shutterSpeed) == ["1/60", "1/125", "1/250"])
        #expect(full([0x18, 0x1B, 0x1D, 0x20, 0x23, 0x25, 0x28, 0x2B, 0x2D, 0x30], .aperture, .aperture) == ["f/2", "f/2.8", "f/4", "f/5.6"])
        #expect(full([0x48, 0x4B, 0x4D, 0x50, 0x53, 0x55, 0x58], .iso, .iso) == ["100", "200", "400"])
    }

    @Test func quality() {
        let both = bytes("02 00 00 00 10 00 00 00 06 00 00 00 00 00 00 00 03 00 00 00 10 00 00 00 01 00 00 00 0f 00 00 00 02 00 00 00")
        var offset = 0
        let quality = ImageQuality(ByteReader(both), at: &offset)
        #expect(offset == both.count)
        #expect(quality?.name == "cRAW + Small 2 Normal")
        #expect(quality.map { ImageQuality(code: $0.code) } == quality)
        #expect(quality?.data == both)
        #expect(ImageQuality(code: 0x8003).name == "Large Fine JPEG")
        #expect(ImageQuality(code: 0xC004).name == "RAW")
    }

    /// The entries are examples from libgphoto2's notes on real cameras.
    @Test func displayReports() {
        let newer = CanonDisplay.read(bytes("1f 00 00 00 0e 00 00 00 01 01 a0 0c 00 6b 00 01 03 00 58 00 2d 00 30 00 01 01 00 6b 68 28 00"), version: 0x13)
        #expect(newer[.shutterSpeed] == .init(code: 0x6B, isLit: true, ends: [0xA0, 0x0C]))
        #expect(newer[.aperture] == .init(code: 0x30, isLit: true, ends: [0x58, 0x2D]))
        #expect(newer[.iso] == .init(code: 0x6B, isLit: true))
        // A 5DS R leaves out what did not change.
        let older = CanonDisplay.read(bytes("0d 00 00 00 04 00 00 00 01 01 5b 30 30"), version: 0x0B)
        #expect(older == [.aperture: .init(code: 0x30, isLit: true, ends: [0x5B, 0x30])])
        #expect(CanonDisplay.read(bytes("1f 00 00 00 0e 00 00 00 01 01 a0"), version: 0x13).isEmpty)
        #expect(CanonDisplay.read(bytes("1f 00"), version: 0x13).isEmpty)
        #expect(CanonDisplay.read(bytes("0d 00 00 00 04 00 00 00 01 01 5b 30 30"), version: 3).isEmpty)
    }

    @Test func meterValuesAreRoundedToKnownOnes() {
        #expect(CanonValue.metered(0x71, of: .shutterSpeed)?.name == "1/125")
        #expect(CanonValue.metered(0x30, of: .aperture)?.name == "f/5.6")
        #expect(CanonValue.metered(0, of: .iso) == nil)
        #expect(CanonValue.metered(0xFF, of: .shutterSpeed) == nil)
    }

    @Test func timingSummary() {
        var timings = Timings()
        for value in 1...100 { timings.add(.shutter, Double(value)) }
        #expect(timings.summary(.shutter) == .init(count: 100, median: 50, p95: 95))
        #expect(timings.summary(.connect) == nil)
    }
}

@Suite struct SessionTests {
    @Test func opensAndReadsSettings() async throws {
        let session = try await openSession(makeCamera())
        let state = await session.state
        #expect(state.values[.shutterSpeed] == 0x70)
        #expect(state.choices[.iso]?.count == 11)
        #expect(await session.info.model == "Canon EOS R5")
        let status = await session.status
        #expect(status.values[.shutterSpeed] == SettingValue("1/125"))
        #expect(status.choices[.mode]?.map(\.name) == ["M", "Av", "Tv", "P", "Fv"])
        let qualities = status.choices[.quality]?.map(\.name) ?? []
        #expect(qualities.count == 23 && Set(["RAW", "cRAW", "RAW + Large Fine", "cRAW + Small 1 Normal"]).isSubset(of: qualities), "\(qualities)")
        #expect(status.values[.quality]?.name == "Large Fine JPEG")
        #expect(status.abilities == Set(CameraAbility.allCases))
        #expect(status.photosLeft == 999)
        #expect(status.battery == 100)
    }

    @Test func changesASetting() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.set(.iso, to: 0x58)
        try await session.pollEvents()
        #expect(await camera.values[.iso] == 0x58)
        #expect(await session.state.values[.iso] == 0x58)
    }

    @Test func retriesWhileBusyThenGivesUp() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        await camera.fail(CanonOperation.setProperty, with: [0x2019, 0x2019])
        try await session.set(.iso, to: 0x50)
        #expect(await camera.values[.iso] == 0x50)
        await camera.fail(CanonOperation.setProperty, with: [0x2002])
        await #expect(throws: CameraError.refused(operation: 0x9110, response: 0x2002)) {
            try await session.set(.iso, to: 0x48)
        }
    }

    @Test func bodiesWithoutKeepAwakeStayConnected() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        await camera.fail(CanonOperation.keepDeviceOn, with: [0x2005])
        try await session.keepAwake()
    }

    @Test func liveView() async throws {
        let session = try await openSession(makeCamera())
        #expect(try await session.liveFrame() == nil)
        try await session.startLiveView()
        #expect(try await session.liveFrame()?.jpeg.count == 7)
    }

    @Test func liveViewSaysHowTheCameraIsHeld() async throws {
        // As an R6 Mark III sent it: 28 degrees counterclockwise, looking down a little.
        func body(_ words: [UInt32]) -> Data {
            var data = Data()
            for word in words { data.append(le: word) }
            return data
        }
        #expect(LiveView.level(body([2, 0, 2800, 35900])) == CameraLevel(roll: 28, pitch: -1))
        #expect(LiveView.level(body([2, 1, 27000, 0]))?.roll == -90 && LiveView.level(body([2, 4, 18000, 0]))?.roll == 180)
        // Not measuring, nonsense, too short.
        for bad: [UInt32] in [[0, 0, 0, 0], [1, 0, 9000, 0], [2, 0, 36001, 0], [2, 0, .max, 0], [2, 0, 9000]] { #expect(LiveView.level(body(bad)) == nil) }

        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.startLiveView()
        #expect(try await session.liveFrame()?.level == CameraLevel(roll: 0, pitch: 0))
        for roll in [-10.0, -88, -90, 90] {
            await camera.hold(roll: roll, pitch: 3)
            #expect(try await session.liveFrame()?.level == CameraLevel(roll: roll, pitch: 3))
        }
        // The report has each clearly different way once.
        #expect(await session.levels.seen.map { $0.numbers[2] } == [0, 27200, 9000])
        #expect(await session.notes.contains { $0.hasPrefix("Level: ") && $0.contains("2 0 roll 272 pitch 3") })
        await session.close()
        #expect(await !camera.calls.contains { $0.operation == CanonOperation.reportLevel })
    }

    @Test func asksForTheLevelOnlyIfItDoesNotCome() async throws {
        let camera = makeCamera()
        await camera.setLevelWaits(true)
        let session = try await openSession(camera)
        try await session.startLiveView()
        for _ in 0..<10 { #expect(try await session.liveFrame()?.level == nil) }
        #expect(try await session.liveFrame()?.level != nil)
        #expect(await session.levels.description.hasPrefix("asked for and taken, "))
        await session.close()
        #expect(await camera.calls.filter { $0.operation == CanonOperation.reportLevel }.map(\.parameters) == [[1], [0]])
        // One that does not know how is asked now and then, and works on.
        var log = LevelLog()
        var asked = 0
        for _ in 1...3000 where log.add(Data(), at: .zero) { asked += 1 }
        #expect(asked == 3)
    }

    @Test func shutterIsReleasedWhenTheShotFails() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        await camera.fail(CanonOperation.releaseOn, with: [PTPResponse.ok, 0x2002])
        await #expect(throws: CameraError.self) { try await session.takePhoto(autofocus: false) }
        let released = await camera.calls.filter { $0.operation == CanonOperation.releaseOff }.map(\.parameters)
        #expect(released == [[2], [1]])
    }

    @Test func waitsWhenBusyAndTellsWhenFocusFails() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        let busy = PTPResponse.deviceBusy
        await camera.fail(CanonOperation.releaseOn, with: Array(repeating: busy, count: 15) + [PTPResponse.ok, busy, busy])
        try await session.takePhoto(autofocus: true)

        await camera.fail(CanonOperation.releaseOn, with: [PTPResponse.ok] + Array(repeating: busy, count: 21))
        await #expect(throws: CameraError.notFocused) { try await session.takePhoto(autofocus: true) }
        #expect(await session.lastShot.contains("full press refused with 0x2019"))
        #expect(await camera.calls.last == .init(operation: CanonOperation.releaseOff, parameters: [1]))

        // Without autofocus, focus cannot be the reason.
        await camera.fail(CanonOperation.releaseOn, with: [PTPResponse.ok] + Array(repeating: busy, count: 21))
        await #expect(throws: CameraError.refused(operation: CanonOperation.releaseOn, response: busy)) {
            try await session.takePhoto(autofocus: false)
        }
        try await session.takePhoto(autofocus: false)
        #expect(await camera.calls.contains(.init(operation: CanonOperation.releaseOn, parameters: [2, 1])))
    }

    /// For an app that copies nothing, a camera that was set to shoot only to a computer is switched to its card, and back at the end.
    @Test func keepsPhotosOnTheCard() async throws {
        let first = try await openSession(makeCamera())
        try await first.setDestination(.computer)
        let camera = makeCamera(), session = try await openSession(camera)
        try await session.keepOnCard()
        #expect(await session.state.values[.captureDestination] == 2)
        try await first.keepOnCard()
        #expect(await first.state.values[.captureDestination] == 2)
        try await first.takePhoto(autofocus: false)
        try await first.pollEvents()
        #expect(await first.takePendingObjects().map(\.isHeldForHost) == [false])
    }

    @Test(arguments: [CaptureDestination.card, .computer])
    func shootsAndSaves(_ destination: CaptureDestination) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.setDestination(destination)
        try await session.takePhoto(autofocus: true)
        try await session.pollEvents()
        let objects = await session.takePendingObjects()
        try #require(objects.count == 1)
        #expect(objects[0].isHeldForHost == (destination == .computer))

        let first = try await PhotoStore.save(objects[0], from: session, in: root, as: objects[0].fileName)
        let second = try await PhotoStore.save(objects[0], from: session, in: root, as: objects[0].fileName)
        try await session.confirmStored(objects[0])
        #expect(try await Data(contentsOf: first) == camera.photo)
        #expect(first.lastPathComponent == "DEMO0001.JPG")
        #expect(second.lastPathComponent == "DEMO0001-2.JPG")
        #expect(await session.takePendingObjects().isEmpty)
    }

    @Test func aPhotoStaysTheSameWhileTheNextOneIsTaken() async throws {
        let first = Data(repeating: 1, count: 5000), second = Data(repeating: 2, count: 7000)
        let camera = SimulatedCamera(photo: first, frame: Data([2]))
        let session = CameraSession(transport: camera)
        try await session.open()
        try await session.takePhoto(autofocus: false)
        await camera.setPhoto(second)
        try await session.takePhoto(autofocus: false)
        try await session.pollEvents()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var copies: [Data] = []
        for object in await session.takePendingObjects() {
            copies.append(try Data(contentsOf: await PhotoStore.save(object, from: session, in: folder, as: object.fileName)))
        }
        #expect(copies == [first, second])
    }

    @Test func incompleteDownloadLeavesNothingBehind() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = try await openSession(makeCamera(photoSize: 100))
        let tooBig = CameraObject(handle: 1, format: 0x3801, size: 200, name: "A.JPG", isHeldForHost: false)
        await #expect(throws: CameraError.shortTransfer(expected: 200, received: 100)) {
            _ = try await PhotoStore.save(tooBig, from: session, in: root, as: "A.JPG")
        }
        let left = try FileManager.default.subpathsOfDirectory(atPath: root.path)
        #expect(left.isEmpty)
    }

    @Test func photosSurviveALostConnection() async throws {
        let camera = makeCamera()
        let first = try await openSession(camera)
        try await first.startLiveView()
        for _ in 0..<2 { try await first.takePhoto(autofocus: true) }
        try await first.pollEvents()
        let photos = await first.takePendingObjects()
        #expect(photos.count == 2)

        await camera.setUnplugged(true)
        await #expect(throws: CameraError.disconnected) { try await first.download(photos[0]) { _ in } }
        await camera.setUnplugged(false)

        let second = CameraSession(transport: camera, following: first)
        try await second.open()
        #expect(try await second.stillHas(photos[0]))
        // The camera now uses this handle for another photo.
        await camera.rename(photos[1].handle, to: "OTHER.JPG")
        #expect(try await !second.stillHas(photos[1]))
        #expect(try await !second.stillHas(CameraObject(handle: 1, format: 0, size: 1, name: "A", isHeldForHost: false)))
        // Settings changed before the fault are still put back at the end.
        await second.close()
        #expect(await camera.values[.liveViewOutput] == 0)
    }

    @Test func tellsALostLinkFromARefusal() {
        #expect(CameraError.isLinkLost(CameraError.noReply))
        #expect(CameraError.isLinkLost(CameraError.linkFailed("USB")))
        #expect(!CameraError.isLinkLost(CameraError.refused(operation: 0x9153, response: 0x2002)))
        #expect(!CameraError.isLinkLost(CocoaError(.fileWriteOutOfSpace)))
    }


    /// The camera reports a change a moment later, and live view can be wanted back before that.
    @Test func liveViewComesBackAtOnce() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.startLiveView()
        try await session.pollEvents()
        await session.stopLiveView()
        #expect(await camera.values[.liveViewOutput] == 0)
        try await session.startLiveView()
        #expect(await camera.values[.liveViewOutput] == 2)
        await session.close()
        #expect(await camera.values[.liveViewOutput] == 0)
    }

    @Test func closingRestoresTheCamera() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.setDestination(.computer)
        try await session.startLiveView()
        await session.close()
        #expect(await camera.values[.captureDestination] == 2)
        #expect(await camera.values[.liveViewOutput] == 0)
        #expect(await camera.calls.last == .init(operation: CanonOperation.setEventMode, parameters: [0]))
    }

    @Test func shootingModes() async throws {
        // Only what the camera offers, without bulb; a guess for the R5; nothing for a body with a dial.
        #expect(CanonProperty.shootingModes(offered: [0, 1, 2, 3, 4, 0x37], camera: "Canon EOS R5") == [3, 2, 1, 0, 0x37])
        #expect(CanonProperty.shootingModes(offered: [], camera: "Canon EOS R5 C") == [3, 2, 1, 0, 0x37])
        #expect(CanonProperty.shootingModes(offered: [], camera: "Canon EOS 5DS R").isEmpty)
        #expect(CanonProperty.shootingModes(offered: [], camera: "Canon EOS R7").isEmpty)
        #expect(!CanonProperty.shootingModes(offered: [], camera: "Canon EOS R3").isEmpty)

        let session = try await openSession(makeCamera())
        try await session.set(.exposureMode, to: 2)
        try await session.pollEvents()
        #expect(await session.state.values[.exposureMode] == 2)
        #expect(await session.state.choices[.shutterSpeed] == [])
        #expect(await session.state.choices[.aperture]?.isEmpty == false)
    }

    private func camera(_ model: String, hasModeDial: Bool = false) -> SimulatedCamera {
        SimulatedCamera(photo: Data([1, 2, 3]), frame: Data([0xFF, 0xD8, 0xFF, 0xD9]), hasBulbCommand: false, model: model, hasModeDial: hasModeDial)
    }

    @Test func choosesTheModeInPlaceOfTheDial() async throws {
        let camera = camera("Canon EOS R6m2", hasModeDial: true), session = try await openSession(camera)
        #expect(await session.status.choices[.mode]?.map(\.name) == ["M", "Av", "Tv", "P", "Fv", "C1"])
        #expect(await !camera.isDialOverruled)
        try await session.setAndWait(.mode, to: SettingValue("Av"))
        #expect(await camera.values[.exposureMode] == 2)
        #expect(await camera.isDialOverruled)
        await session.close()
        #expect(await !camera.isDialOverruled)
    }

    /// The R5 was tried on a real camera as it is, so nothing may change for it.
    @Test func leadsTheR5AsBefore() async throws {
        let camera = makeCamera(), session = try await openSession(camera)
        try await session.setAndWait(.mode, to: SettingValue("Av"))
        try await session.takePhoto(autofocus: true)
        let calls = await camera.calls
        #expect(calls.prefix(3).map(\.operation) == [CanonOperation.setRemoteMode, PTPOperation.getDeviceInfo, CanonOperation.setEventMode])
        #expect(calls.first?.parameters == [1])
        #expect(!calls.contains { [CanonOperation.overruleDial, CanonOperation.release].contains($0.operation) })
        #expect(calls.filter { $0.operation == CanonOperation.releaseOn }.map(\.parameters) == [[1, 0], [2, 0]])
    }

    @Test(arguments: [("Canon EOS M50", UInt32(0x15), UInt32(8)), ("Canon EOS M50m2", 0x15, 2), ("Canon EOS M6 Mark II", 1, 2)])
    func leadsAnEOSM(_ model: String, _ mode: UInt32, _ output: UInt32) async throws {
        let camera = camera(model), session = try await openSession(camera)
        #expect(await camera.remoteMode == mode)
        try await session.startLiveView()
        #expect(await camera.values[.liveViewOutput] == output)
        #expect(try await session.liveFrame() != nil)
        try await session.takePhoto(autofocus: false)
        try await session.pollEvents()
        #expect(await session.takePendingObjects().count == 1)
        #expect(await camera.calls.last { $0.operation == CanonOperation.releaseOff }?.parameters == [3])
        #expect(await !session.status.abilities.contains(.bulb))
        await session.close()
        #expect(await camera.values[.liveViewOutput] == 0)
    }

    /// One that wants its own way from the start.
    @Test func leadsAnEOSMThatRefusesTheUsualWay() async throws {
        let camera = camera("Canon EOS M3")
        await camera.fail(CanonOperation.setRemoteMode, with: [0x2002])
        _ = try await openSession(camera)
        #expect(await camera.remoteMode == 0x15)
        let other = makeCamera()
        await other.fail(CanonOperation.setRemoteMode, with: [0x2002])
        await #expect(throws: CameraError.refused(operation: CanonOperation.setRemoteMode, response: 0x2002)) { try await openSession(other) }
    }

    @Test func takesPhotosWithAnOldBody() async throws {
        let camera = camera("Canon EOS 40D"), session = try await openSession(camera)
        try await session.takePhoto(autofocus: true)
        try await session.pollEvents()
        #expect(await session.takePendingObjects().count == 1)
        #expect(await !camera.calls.contains { [CanonOperation.releaseOn, CanonOperation.releaseOff].contains($0.operation) })
        await camera.setReleaseAnswer(1)
        await #expect(throws: CameraError.notFocused) { try await session.takePhoto(autofocus: true) }
    }

    @Test func saysWhenAModelCannotBeControlled() async throws {
        await #expect(throws: CameraError.notControllable) { try await openSession(camera("Canon EOS M")) }
    }

    @Test func hidesAnISOWithoutAName() async throws {
        let session = try await openSession(camera("Canon EOS 77D"))
        #expect(await session.state.choices[.iso]?.contains(1) == true)
        #expect(await session.status.choices[.iso]?.map(\.name).prefix(2) == ["Auto", "100"])
    }

    @Test func setsInPlainWords() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.setAndWait(.quality, to: SettingValue("cRAW + Large Fine"))
        #expect(await camera.values[.quality] == 0x8003_C003)
        try await session.setAndWait(.kelvin, to: SettingValue("4300 K", amount: 4300))
        #expect(await camera.values[.kelvin] == 4300)
        await #expect(throws: CameraError.notSupported) { try await session.set(.iso, to: SettingValue("Bright")) }
    }

    @Test func focusesAtAPlace() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.startLiveView()
        let live = Task { while !Task.isCancelled { _ = try await session.liveFrame() } }
        defer { live.cancel() }
        #expect(try await session.focus(at: CGPoint(x: 0.25, y: 0.75)) == .focused)
        let frame = try #require(try await session.liveFrame()?.focus.first)
        #expect(frame.state == .focused)
        #expect(abs(frame.area.midX - 0.25) < 0.001 && abs(frame.area.midY - 0.75) < 0.001)
        #expect(await camera.calls.contains(.init(operation: CanonOperation.endFocus, parameters: [])))

        await camera.setCanFocus(false)
        #expect(try await session.focus(at: .zero) == .notFocused)
        try await session.moveFocus(.small, .near)
        try await session.moveFocus(.large, .far)
        #expect(await camera.lens == 109)
    }

    @Test func showsWhatTheCameraMeters() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        // On M nothing is left to the camera.
        #expect(await session.status.inUse(.shutterSpeed)?.name == "1/125")
        try await session.set(.mode, to: SettingValue("Av"))
        try await session.pollEvents()
        var status = await session.status
        #expect(status.isAutomatic(.shutterSpeed) && !status.isAutomatic(.aperture) && !status.isAutomatic(.iso))
        #expect(status.inUse(.shutterSpeed)?.name == "1/125")
        // The right side of the scene is brighter.
        _ = try await session.focus(at: CGPoint(x: 0.75, y: 0.5))
        try await session.pollEvents()
        status = await session.status
        #expect(status.inUse(.shutterSpeed)?.name == "1/250")
        // What was set by hand stays apart, so that a saved setup does not take the meter's value.
        #expect(status.values[.shutterSpeed]?.name == "1/125")
        await session.close()
    }

    @Test func locksAndFreesEachValueOnFv() async throws {
        let session = try await openSession(makeCamera())
        try await session.setAndWait(.mode, to: SettingValue("Fv"))
        try await session.pollEvents()
        var status = await session.status
        for setting in CameraStatus.exposure {
            #expect(status.isAutomatic(setting) && status.canBeAuto(setting))
            #expect(status.inUse(setting)?.isAuto == false)
            #expect(!status.scale(of: setting).contains(.auto))
        }
        // Turning goes on from what the camera has chosen.
        let place = try #require(status.place(of: .auto, on: .shutterSpeed))
        #expect(status.scale(of: .shutterSpeed)[place] == status.inUse(.shutterSpeed))
        try await session.setAndWait(.shutterSpeed, to: SettingValue("1/60"))
        status = await session.status
        #expect(!status.isAutomatic(.shutterSpeed) && status.isAutomatic(.aperture) && !status.isManual)
        try await session.setAndWait(.aperture, to: SettingValue("f/4"))
        try await session.setAndWait(.iso, to: SettingValue("400"))
        #expect(await session.status.isManual)
        for setting in CameraStatus.exposure {
            let reset = try #require(await session.status.resetValue(of: setting))
            try await session.setAndWait(setting, to: reset)
        }
        status = await session.status
        #expect(CameraStatus.exposure.allSatisfy(status.isAutomatic))
        // What was set by hand comes back with the old mode.
        try await session.setAndWait(.mode, to: SettingValue("M"))
        try await session.pollEvents()
        status = await session.status
        #expect(status.inUse(.shutterSpeed)?.name == "1/125" && !status.canBeAuto(.shutterSpeed) && status.canBeAuto(.iso))
    }

    /// Which code stands for Auto on Fv is not known for every camera, so the list it offers decides.
    @Test func findsAutoAmongWhatIsOffered() {
        // From an EOS R5 on Fv. The same 4 is Bulb elsewhere.
        #expect(CanonValue.autoCode(of: .shutterSpeed, offered: [4, 0x10, 0x13, 0xA0]) == 4)
        #expect(CanonValue.autoCode(of: .aperture, offered: [0xFF, 0x20, 0x50]) == 0xFF)
        #expect(CanonValue.autoCode(of: .iso, offered: [0, 0x40, 0x48]) == 0)
        #expect(CanonValue.autoCode(of: .shutterSpeed, offered: [0, 0x70, 0x73]) == 0)
        #expect(CanonValue.autoCode(of: .aperture, offered: [0x30, 0xB0]) == 0xB0)
        #expect(CanonValue.autoCode(of: .shutterSpeed, offered: [0xFFFF, 0x70, 0x73]) == 0xFFFF)
        #expect(CanonValue.autoCode(of: .shutterSpeed, offered: [0x70, 0x73]) == 0)
        #expect(CanonValue.autoCode(of: .shutterSpeed, offered: [0xFE, 0xFF, 0x70]) == 0, "Two unknown codes say nothing")
    }

    /// The display report of an EOS R5 on Fv with everything on Auto and the meter at rest. It repeats the codes for Auto.
    @Test func doesNotTakeAutoForAValue() {
        let body = Data([0x23, 0, 0, 0, 0x0E, 0, 0, 0, 1, 1, 0xA0, 0x10, 0, 4, 0, 1, 1, 0, 0x50, 0, 0x20, 0, 0xFF, 0,
                         1, 3, 0, 0, 0x60, 0x20, 0])
        let readings = CanonDisplay.read(body, version: 0x13)
        #expect(readings[.shutterSpeed]?.code == 4 && readings[.aperture]?.code == 0xFF && readings[.iso]?.code == 0)
        for (property, reading) in readings { #expect(CanonValue.metered(reading.code, of: property) == nil) }
    }

    /// The numbers of an EOS R5 with a lens from f/2.8 to f/22.
    @Test func knowsHowFarTheCameraCanGo() throws {
        let body = Data([0x23, 0, 0, 0, 0x0E, 0, 0, 0, 1, 1, 0xA0, 0x10, 0, 0x88, 0, 0, 1, 0, 0x50, 0, 0x20, 0, 0x20, 0,
                         1, 3, 0, 0, 0x60, 0x20, 0])
        let readings = CanonDisplay.read(body, version: 0x13)
        let apertures = CanonValue.scale(between: try #require(readings[.aperture]).ends, of: .aperture).map(\.name)
        #expect(apertures.first == "f/2.8" && apertures.last == "f/22" && apertures.count == 19 && Set(apertures).count == 19)
        let speeds = CanonValue.scale(between: try #require(readings[.shutterSpeed]).ends, of: .shutterSpeed).map(\.name)
        #expect(speeds.first == "30\"" && speeds.last == "1/8000" && !speeds.contains("Bulb"))
        #expect(readings[.shutterSpeed]?.isLit == true && readings[.aperture]?.isLit == false)
        #expect(CanonValue.scale(between: [0, 0], of: .aperture).isEmpty && CanonValue.scale(between: [0x50, 0xFF], of: .aperture).isEmpty)
    }

    @Test func theApertureFloatsOnTv() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.setAndWait(.mode, to: SettingValue("Tv"))
        try await session.pollEvents()
        var status = await session.status
        #expect(status.isAutomatic(.aperture) && !status.canTurn(.aperture) && !status.canBeAuto(.aperture))
        let before = try #require(status.place(of: status.inUse(.aperture), on: .aperture))
        #expect(status.scale(of: .aperture).count > 10 && status.end(of: .aperture) == nil && status.lightLimit == nil)
        try await session.setAndWait(.exposureCompensation, to: SettingValue("+1.0", amount: 1))
        try await session.pollEvents()
        status = await session.status
        #expect(status.place(of: status.inUse(.aperture), on: .aperture) == before - 3, "One stop more light is three marks")
        // Far too fast for this light.
        try await session.setAndWait(.shutterSpeed, to: SettingValue("1/500", amount: 1 / 500))
        try await session.pollEvents()
        status = await session.status
        #expect(status.inUse(.aperture)?.name == "f/2.8" && status.end(of: .aperture) == .most && status.lightLimit == .most)
        status.values[.iso] = .auto
        #expect(status.lightLimit == nil, "The ISO can still make up for it")
    }

    @Test func wakesTheMeterWithoutTakingAPhoto() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.setAndWait(.mode, to: SettingValue("Tv"))
        try await session.pollEvents()
        let old = await session.status.inUse(.aperture)
        await camera.restMeter()
        try await session.setAndWait(.exposureCompensation, to: SettingValue("-1.0", amount: -1))
        try await session.pollEvents()
        #expect(await session.status.inUse(.aperture) == old)
        #expect(await session.status.isUnmeasured)
        // A photo at the same moment waits its turn, and the button is up in the end.
        async let measuring: Void = session.measureLight()
        async let photo: Void = session.takePhoto(autofocus: true)
        _ = try await (measuring, photo)
        await session.measureLight()
        try await session.pollEvents()
        #expect(await session.status.inUse(.aperture) != old)
        #expect(await !session.status.isUnmeasured)
        #expect(await session.takePendingObjects().count == 1)
        #expect(await camera.calls.last { $0.operation == CanonOperation.releaseOn || $0.operation == CanonOperation.releaseOff }?.operation == CanonOperation.releaseOff)
        #expect(await session.notes.contains { $0.hasPrefix("Meter: ") && $0.contains("taken") })
    }

    @Test func aBusyCameraIsNotMeasured() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.holdShutter(autofocus: false)
        let count = await camera.calls.count
        await session.measureLight()
        #expect(await camera.calls.count == count)
        await session.letGo()
        await session.measureLight()
        #expect(await camera.calls.suffix(2).map(\.parameters) == [[1, 1], [1]])
    }

    @Test func reportsHowTheDisplaysChanged() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.setAndWait(.mode, to: SettingValue("Fv"))
        try await session.pollEvents()
        _ = try await session.liveFrame()
        let notes = await session.notes
        #expect(await session.displays.count > 1)
        #expect(notes.contains { $0.hasPrefix("Displays: ") && $0.contains(" s 01 01 a0 10") })
        #expect(notes.contains { $0.hasPrefix("Live view: ") })
        #expect(LiveView.parts(of: Data([9, 0, 0, 0, 1, 0, 0, 0, 7, 10, 0, 0, 0, 3, 0, 0, 0, 5, 6])).map(\.body) == [Data([5, 6])])
    }

    @Test(arguments: [CaptureDestination.card, .computer])
    func takesAPhotoOnTwoCardsOnce(_ destination: CaptureDestination) async throws {
        let camera = makeCamera()
        await camera.setUsesBothCards(true)
        let session = try await openSession(camera)
        try await session.setDestination(destination)
        try await session.takePhoto(autofocus: true)
        try await session.takePhoto(autofocus: true)
        try await session.pollEvents()
        let objects = await session.takePendingObjects()
        #expect(objects.map(\.fileName) == ["DEMO0001.JPG", "DEMO0002.JPG"])
        for object in objects { try await session.confirmStored(object) }
        // Both copies in the camera's memory are let go, or it would fill up.
        #expect(await camera.calls.filter { $0.operation == CanonOperation.transferComplete }.count == (destination == .computer ? 4 : 0))
    }

    @Test func keepsBothFilesOfARawAndJpegPair() async throws {
        let camera = makeCamera()
        await camera.setUsesBothCards(true)
        await camera.change(.quality, to: 0x8003_C004)
        let session = try await openSession(camera)
        try await session.takePhoto(autofocus: true)
        try await session.pollEvents()
        #expect(await session.takePendingObjects().map(\.fileName) == ["DEMO0001.CR3", "DEMO0001.JPG"])
    }

    @Test func saysAutoUntilTheMeterAnswers() {
        var status = CameraStatus()
        status.values = [.mode: SettingValue("Av"), .shutterSpeed: SettingValue("1/125")]
        #expect(status.inUse(.shutterSpeed)?.name == "1/125")
        status.abilities = [.meter]
        #expect(status.inUse(.shutterSpeed)?.name == "Auto")
        status.metered[.shutterSpeed] = .init(value: SettingValue("1/60"), isLive: true)
        #expect(status.inUse(.shutterSpeed)?.name == "1/60")
        status.values[.mode] = SettingValue("M")
        #expect(status.inUse(.shutterSpeed)?.name == "1/125")
    }

    @Test func magnifiesAroundAPlace() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.zoom(5, center: CGPoint(x: 0.5, y: 1))
        #expect(await camera.zoomCorner == CGPoint(x: 3276, y: 4371))
    }

    @Test func showsDepthOfFieldAndOpensTheLensAgain() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        #expect(await session.status.abilities.contains(.depthPreview))
        try await session.startLiveView()
        try await session.previewDepth(true)
        #expect(await camera.values[.depthPreview] == 1)
        await session.stopLiveView()
        #expect(await camera.values[.depthPreview] == 0)
    }

    @Test func aDownloadLetsOthersGoFirst() async throws {
        let camera = makeCamera(photoSize: 3 << 20), session = try await openSession(camera)
        try await session.takePhoto(autofocus: false)
        try await session.pollEvents()
        let object = try #require(await session.takePendingObjects().first)
        let turns = Counter()
        try await session.download(object, turn: { await turns.add() }) { _ in }
        #expect(await turns.count == 3)
    }

    @Test func recordsMovies() async throws {
        let camera = makeCamera(photoSize: 10), session = try await openSession(camera)
        #expect(await session.status.abilities.contains(.movie))
        // The change to movies can take a moment.
        await camera.fail(CanonOperation.setProperty, with: [0x2002, 0x2002])
        try await session.startMovie()
        #expect(await session.status.isRecording)
        #expect(await camera.values[.recording] == 4)
        try await session.stopMovie()
        try await session.pollEvents()
        #expect(await session.status.isRecording == false)
        #expect(await camera.isInMovieMode == false)
        let files = await session.takePendingObjects()
        #expect(files.map(\.isMovie) == [true])

        // Closing the connection also ends a movie.
        try await session.startMovie()
        await session.close()
        #expect(await camera.values[.recording] == 0)
        #expect(await camera.isInMovieMode == false)
    }

    @Test func leavesMovieModeWhenRecordingFails() async throws {
        let camera = makeCamera(photoSize: 10), session = try await openSession(camera)
        await camera.fail(CanonOperation.setProperty, with: Array(repeating: 0x2002, count: 10))
        await #expect(throws: CameraError.self) { try await session.startMovie() }
        #expect(await camera.isInMovieMode == false)
        #expect(await session.status.isRecording == false)
    }

    @Test func closingEndsZoom() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.zoom(5, center: nil)
        await session.close()
        let zooms = await camera.calls.filter { $0.operation == CanonOperation.zoom }.map(\.parameters)
        #expect(zooms == [[5], [1]])
    }

    @Test func fileNamesStayInsideTheFolder() {
        #expect(PhotoStore.safeName("../../x.jpg") == "_._.._x.jpg")
        #expect(PhotoStore.safeName("IMG_0001.CR3") == "IMG_0001.CR3")
    }

    @Test func shutterCountOverUSB() async throws {
        let offered = try await openSession(makeCamera())
        #expect(await offered.state.shutterCount == .upTo(mechanical: 12_000, total: 48_000))

        let camera = SimulatedCamera(photo: Data(), frame: Data(), offersShutterCount: false)
        let asked = try await openSession(camera)
        #expect(await asked.state.shutterCount == nil)
        try await asked.requestShutterCount()
        #expect(await asked.state.shutterCount == .upTo(mechanical: 12_000, total: 48_000))
        #expect(await camera.calls.contains(.init(operation: 0x9127, parameters: [0xD167])))
    }

    @Test func shutterCountInPhotos() {
        for file in [Self.jpeg, Self.cr3] {
            #expect(ShutterCount.total(inPhoto: file("Canon EOS R5", 113_356)) == 113_356)
            #expect(ShutterCount.total(inPhoto: file("Canon EOS R5 C", 113_356)) == nil)
            #expect(ShutterCount.total(inPhoto: file("Canon EOS R5", 0)) == nil)
            let whole = file("Canon EOS R5", 5)
            for length in stride(from: 0, to: whole.count - 1, by: 7) {
                #expect(ShutterCount.total(inPhoto: whole.prefix(length)) == nil)
            }
        }
    }

    /// One directory whose values follow it. `base` is where the block starts in its TIFF.
    private static func directory(_ entries: [(tag: UInt16, type: UInt16, value: Data)], base: Int) -> Data {
        var head = Data(), tail = Data()
        head.append(le: UInt16(entries.count))
        for entry in entries {
            head.append(le: entry.tag)
            head.append(le: entry.type)
            if entry.type == 4 {
                head.append(le: UInt32(1))
                head.append(entry.value)
            } else {
                head.append(le: UInt32(entry.value.count))
                head.append(le: UInt32(base + 2 + entries.count * 12 + 4 + tail.count))
                tail.append(entry.value)
            }
        }
        head.append(le: UInt32(0))
        return head + tail
    }

    private static func cameraInfo(_ count: UInt32) -> Data {
        var info = Data(count: 0x0AF1)
        info.append(le: count)
        return info + Data(count: 100)
    }

    private static let tiffHeader = Data([0x49, 0x49, 42, 0, 8, 0, 0, 0])

    private static func jpeg(_ model: String, _ count: UInt32) -> Data {
        func pointer(_ value: Int) -> Data { var d = Data(); d.append(le: UInt32(value)); return d }
        let name = Data(model.utf8) + Data([0])
        let exifAt = 8 + directory([(0x0110, 2, name), (0x8769, 4, pointer(0))], base: 8).count
        let notesAt = exifAt + 2 + 12 + 4
        let notes = directory([(0x000D, 7, cameraInfo(count))], base: notesAt)
        let main = directory([(0x0110, 2, name), (0x8769, 4, pointer(exifAt))], base: 8)
        let exif = directory([(0x927C, 7, notes)], base: exifAt)
        let body = Data("Exif\0\0".utf8) + tiffHeader + main + exif
        let length = body.count + 2
        return Data([0xFF, 0xD8, 0xFF, 0xE1, UInt8(length >> 8), UInt8(length & 255)]) + body + Data([0xFF, 0xDA])
    }

    private static func cr3(_ model: String, _ count: UInt32) -> Data {
        func box(_ name: String, _ body: Data) -> Data {
            let size = UInt32(body.count + 8)
            return Data([24, 16, 8, 0].map { UInt8(size >> $0 & 255) }) + Data(name.utf8) + body
        }
        func big(_ values: UInt32...) -> Data { values.reduce(into: Data()) { $0.append(le: $1.byteSwapped) } }
        // The camera record track: an unrelated record, then exposure notes, then the maker notes.
        func block(_ tag: UInt32, _ body: Data) -> Data {
            var data = Data(); data.append(le: UInt32(body.count + 8)); data.append(le: tag); return data + body
        }
        func record(_ type: UInt16, _ body: Data) -> Data {
            var data = Data(); data.append(le: UInt32(body.count + 12)); data.append(le: type)
            return data + Data([1, 1, 0, 1, 255, 255]) + body
        }
        let notes = tiffHeader + directory([(0x000D, 7, cameraInfo(count))], base: 8)
        let exposure = tiffHeader + directory([(0x9003, 2, Data("2026-12-24".utf8))], base: 8)
        let records = record(1, Data(count: 12)) + record(7, block(0x8769, exposure) + block(0x927C, notes))
        func movie(start: Int) -> Data {
            let main = tiffHeader + directory([(0x0110, 2, Data(model.utf8) + Data([0]))], base: 8)
            func track(_ kind: String) -> Data {
                box("trak", box("mdia", box("minf", box("stbl",
                    box("stsd", big(0, 1, 16) + Data(kind.utf8)) + box("stsz", big(0, 0, 1, UInt32(records.count)))
                        + box("co64", big(0, 1, 0, UInt32(start)))))))
            }
            return box("ftyp", Data("crx ".utf8))
                + box("moov", box("uuid", Data(count: 16) + box("CMT1", main)) + track("CRAW") + track("CTMD"))
        }
        // The real file gives this box its size in 64 bits.
        let head = big(1) + Data("mdat".utf8) + big(0, UInt32(records.count + 16))
        return movie(start: movie(start: 0).count + head.count) + head + records
    }
}

private actor Counter {
    private(set) var count = 0
    func add() { count += 1 }
}
