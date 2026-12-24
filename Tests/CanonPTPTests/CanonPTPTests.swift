import CameraSimulator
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
            _ = LiveView.jpeg(in: broken)
        }
    }

    @Test func labels() {
        #expect(ExposureLabel.text(for: 0x70, of: .shutterSpeed) == "1/125")
        #expect(ExposureLabel.text(for: 0x38, of: .shutterSpeed) == "1\"")
        #expect(ExposureLabel.text(for: 0x20, of: .aperture) == "f/2.8")
        #expect(ExposureLabel.text(for: 0x48, of: .iso) == "100")
        #expect(ExposureLabel.text(for: 0, of: .iso) == "Auto")
        #expect(ExposureLabel.text(for: 0x0B, of: .exposureCompensation) == "+1.3")
        #expect(ExposureLabel.text(for: 0xFD, of: .exposureCompensation) == "-0.3")
        #expect(ExposureLabel.text(for: 0xF8, of: .exposureCompensation) == "-1.0")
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
        #expect(try await session.liveViewFrame() == nil)
        try await session.startLiveView()
        #expect(try await session.liveViewFrame()?.count == 7)
    }

    @Test func shutterIsReleasedWhenTheShotFails() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        await camera.fail(CanonOperation.releaseOn, with: [PTPResponse.ok, 0x2002])
        await #expect(throws: CameraError.self) { try await session.takePhoto(autofocus: false) }
        let released = await camera.calls.filter { $0.operation == CanonOperation.releaseOff }.map(\.parameters)
        #expect(released == [[2], [1]])
    }

    @Test(arguments: [CaptureDestination.card, .computer])
    func shootsAndSaves(_ destination: CaptureDestination) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.setDestination(destination)
        try await session.takePhoto()
        try await session.pollEvents()
        let objects = await session.takePendingObjects()
        try #require(objects.count == 1)
        #expect(objects[0].isHeldForHost == (destination == .computer))

        let store = PhotoStore(root: root)
        let first = try await store.save(objects[0], from: session)
        let second = try await store.save(objects[0], from: session)
        try await session.confirmStored(objects[0])
        #expect(try await Data(contentsOf: first) == camera.photo)
        #expect(first.lastPathComponent == "DEMO0001.JPG")
        #expect(second.lastPathComponent == "DEMO0001-2.JPG")
        #expect(await session.takePendingObjects().isEmpty)
    }

    @Test func incompleteDownloadLeavesNothingBehind() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = try await openSession(makeCamera(photoSize: 100))
        let tooBig = CameraObject(handle: 1, format: 0x3801, size: 200, name: "A.JPG", isHeldForHost: false)
        await #expect(throws: CameraError.shortTransfer(expected: 200, received: 100)) {
            _ = try await PhotoStore(root: root).save(tooBig, from: session)
        }
        let left = try FileManager.default.subpathsOfDirectory(atPath: root.path)
        #expect(left.count == 1) // only the dated folder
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

    @Test func fileNamesStayInsideTheFolder() {
        #expect(PhotoStore.safeName("../../x.jpg") == "_._.._x.jpg")
        #expect(PhotoStore.safeName("IMG_0001.CR3") == "IMG_0001.CR3")
    }
}
