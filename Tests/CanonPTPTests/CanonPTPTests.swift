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

    @Test func waitsWhenBusyAndTellsWhenFocusFails() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        let busy = PTPResponse.deviceBusy
        await camera.fail(CanonOperation.releaseOn, with: Array(repeating: busy, count: 15) + [PTPResponse.ok, busy, busy])
        try await session.takePhoto()

        await camera.fail(CanonOperation.releaseOn, with: [PTPResponse.ok] + Array(repeating: busy, count: 21))
        await #expect(throws: CameraError.notFocused) { try await session.takePhoto() }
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

        let first = try await PhotoStore.save(objects[0], from: session, in: root, as: objects[0].fileName)
        let second = try await PhotoStore.save(objects[0], from: session, in: root, as: objects[0].fileName)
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
            _ = try await PhotoStore.save(tooBig, from: session, in: root, as: "A.JPG")
        }
        let left = try FileManager.default.subpathsOfDirectory(atPath: root.path)
        #expect(left.isEmpty)
    }

    @Test func photosSurviveALostConnection() async throws {
        let camera = makeCamera()
        let first = try await openSession(camera)
        try await first.startLiveView()
        for _ in 0..<2 { try await first.takePhoto() }
        try await first.pollEvents()
        let photos = await first.takePendingObjects()
        #expect(photos.count == 2)

        await camera.setUnplugged(true)
        await #expect(throws: CameraError.disconnected) { try await first.download(photos[0]) { _ in } }
        await camera.setUnplugged(false)

        let second = CameraSession(transport: camera, originals: await first.originals)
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

        let session = try await openSession(makeCamera())
        try await session.set(.exposureMode, to: 2)
        try await session.pollEvents()
        #expect(await session.state.values[.exposureMode] == 2)
        #expect(await session.state.choices[.shutterSpeed] == [])
        #expect(await session.state.choices[.aperture]?.isEmpty == false)
    }

    @Test func closingEndsZoom() async throws {
        let camera = makeCamera()
        let session = try await openSession(camera)
        try await session.setZoom(5)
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
