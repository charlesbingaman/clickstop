import CameraSimulator
import Foundation
import Testing
@testable import CanonPTP
@testable import Ingest

/// "2026-12-24 08:15" by the camera's clock.
private func at(_ text: String) -> Date {
    CardEntry.time(text.filter(\.isNumber).prefix(8) + "T" + text.filter(\.isNumber).dropFirst(8) + "00")!
}

private func file(_ name: String, _ time: String, handle: UInt32, size: Int = 100) -> CardFile {
    CardFile(object: CameraObject(handle: handle, format: 0x3801, size: size, name: name, isHeldForHost: false), taken: at(time))
}

/// A shot every five minutes.
private func flurry(_ from: String, count: Int, firstHandle: UInt32) -> [CardShot] {
    CardShot.shots(from: (0..<count).map { index in
        let handle = firstHandle + UInt32(index)
        return CardFile(object: CameraObject(handle: handle, format: 0x3801, size: 100, name: "IMG_\(handle).JPG", isHeldForHost: false),
                        taken: at(from).addingTimeInterval(Double(index) * 300))
    })
}

@Suite struct GroupingTests {
    /// Charles's own example: 8 to 10 in the morning, then 2:30 to 4:30 in the afternoon.
    private let day = flurry("2026-12-24 08:00", count: 25, firstHandle: 1) + flurry("2026-12-24 14:30", count: 25, firstHandle: 100)
    private let twoHours: TimeInterval = 7200

    @Test func splitsADayAtALongBreak() {
        let shoots = CardShoot.shoots(from: day, pause: twoHours)
        #expect(shoots.map(\.shots.count) == [25, 25] && shoots.map(\.day) == ["2026-12-24", "2026-12-24"])
        #expect(shoots[0].end == at("2026-12-24 10:00") && shoots[1].start == at("2026-12-24 14:30"))
        #expect(CardShoot.suggestedNames(for: shoots) == [1: "Morning", 100: "Afternoon"])
    }

    @Test func aDayCanBeOneShoot() {
        for shoots in [CardShoot.shoots(from: day, pause: nil), CardShoot.shoots(from: day, pause: twoHours, joined: [100])] {
            #expect(shoots.count == 1 && CardShoot.suggestedNames(for: shoots) == [1: "Whole day"])
        }
        #expect(CardShoot.shoots(from: day, pause: nil, split: [110]).map(\.id) == [1, 110])
    }

    @Test func aBreakOfExactlyTheChosenLengthSplits() {
        #expect(CardShoot.shoots(from: day, pause: 4.5 * 3600).count == 2)
        #expect(CardShoot.shoots(from: day, pause: 4.5 * 3600 + 1).count == 1)
    }

    @Test func midnightDoesNotCutAShootInTwo() {
        let party = flurry("2026-12-31 22:00", count: 40, firstHandle: 1) // until 1:15
        let morning = flurry("2027-01-01 10:00", count: 5, firstHandle: 100)
        for pause: TimeInterval? in [twoHours, 12 * 3600, nil] {
            let shoots = CardShoot.shoots(from: party + morning, pause: pause)
            #expect(shoots.map(\.shots.count) == [40, 5] && shoots.map(\.day) == ["2026-12-31", "2027-01-01"])
        }
    }

    @Test func namesOnOneDayDiffer() {
        let shots = flurry("2026-12-24 06:00", count: 2, firstHandle: 1) + flurry("2026-12-24 10:00", count: 2, firstHandle: 10)
            + flurry("2026-12-25 06:00", count: 2, firstHandle: 20)
        #expect(CardShoot.suggestedNames(for: CardShoot.shoots(from: shots, pause: twoHours))
            == [1: "Morning", 10: "Morning 2", 20: "Morning"])
        #expect(CardShoot.shoots(from: [], pause: nil).isEmpty)
    }

    @Test func rawAndJPEGAreOneShot() {
        let shots = CardShot.shots(from: [
            file("IMG_0001.CR3", "2026-12-24 08:00", handle: 1), file("IMG_0001.JPG", "2026-12-24 08:00", handle: 2),
            file("IMG_0002.JPG", "2026-12-24 08:01", handle: 3),
            file("IMG_0001.CR3", "2026-12-25 08:00", handle: 4), // the counter started again
            file("IMG_0001.CR3", "2026-12-25 08:00", handle: 5), // and again, in another folder
        ])
        #expect(shots.map { $0.files.map(\.id) } == [[1, 2], [3], [4], [5]])
        #expect(shots[0].name == "IMG_0001" && shots[0].size == 200)
    }
}

@Suite struct CopyLogTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    @Test func remembersCopiesAcrossLaunches() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("copied.txt"), copy = folder.appendingPathComponent("Morning_0001.JPG")
        let photo = file("IMG_0001.JPG", "2026-12-24 08:00", handle: 1)
        var log = CopyLog(file: url)
        #expect(log.status(of: photo) == .new && log.newest == nil)
        try log.add(name: photo.name, size: photo.size, taken: photo.taken, copy: copy)
        #expect(log.status(of: photo) == .copiedAndGone)
        try Data().write(to: copy)
        // A crash in the middle of a line must not damage what comes before or after it.
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\n{\"name\":\"IMG_00".utf8))
        try handle.close()
        try log.add(name: "IMG_0009.JPG", size: 5, taken: nil, copy: copy)

        let again = CopyLog(file: url)
        #expect(again.copy(of: photo)?.path == copy.path)
        #expect(again.status(of: photo) == .copied && again.newest == photo.taken)
        #expect(again.status(of: file("IMG_0001.JPG", "2026-12-24 08:00", handle: 1, size: 101)) == .new)
        #expect(again.status(of: file("IMG_0001.JPG", "2025-12-24 08:00", handle: 1)) == .new)
        #expect(again.status(of: file("IMG_0009.JPG", "2026-12-24 09:00", handle: 1, size: 5)) == .copied)
    }

    @Test func suggestsWhatIsNew() {
        let old = CardShoot.shoots(from: flurry("2026-12-20 08:00", count: 3, firstHandle: 1), pause: nil)[0]
        let new = CardShoot.shoots(from: flurry("2026-12-24 08:00", count: 3, firstHandle: 10), pause: nil)[0]
        func advice(_ shoot: CardShoot, _ copied: Set<UInt32>, _ newest: Date?) -> Advice {
            .on(shoot, copied: copied, newest: newest, lastDay: "2026-12-24")
        }
        #expect(advice(old, [], nil) == .leftBehind && advice(new, [], nil) == .latestDay)
        #expect(advice(old, [1, 2, 3], old.end) == .copied && advice(new, [1, 2, 3], old.end) == .newSinceLastImport)
        #expect(advice(old, [2], old.end) == .partlyCopied(1, restIsNew: true) && advice(old, [], new.end) == .leftBehind)
        // The last photo is copied, so the first was left out on purpose.
        #expect(advice(new, [11, 12], new.end) == .partlyCopied(2, restIsNew: false))
        #expect(!advice(new, [11, 12], new.end).isSuggested && advice(new, [10], new.start).isSuggested)
    }
}

@Suite struct CardTests {
    private func session(_ files: [SimulatedCamera.StoredFile]) async throws -> (SimulatedCamera, CameraSession) {
        let camera = SimulatedCamera(photo: Data([1]), frame: Data([2]))
        await camera.insertCard(files)
        let session = CameraSession(transport: camera)
        try await session.open()
        return (camera, session)
    }

    private let files: [SimulatedCamera.StoredFile] = [
        .init(name: "IMG_0002.JPG", taken: at("2026-12-24 23:30"), data: Data([4, 5]), thumbnail: Data([9])),
        .init(name: "IMG_0001.CR3", taken: at("2026-12-24 08:15"), data: Data(repeating: 7, count: 1_500_000)),
        .init(name: "MVI_0003.MP4", taken: at("2026-12-24 09:00"), data: Data([1])),
    ]

    @Test func bothListingsAgree() async throws {
        let (camera, session) = try await session(files)
        let fast = try await session.cardContents()
        #expect(fast.photos.map(\.name) == ["IMG_0001.CR3", "IMG_0002.JPG"] && fast.movies == 1)
        // The times are the camera's own, although the fast listing is in another zone.
        #expect(fast.photos.map(\.taken) == [at("2026-12-24 08:15"), at("2026-12-24 23:30")])
        #expect(fast.photos[0].size == 1_500_000)
        await camera.fail(CardOperation.getFolder, with: [0x2005])
        #expect(try await session.cardContents() == fast)
        #expect(try await session.thumbnail(of: fast.photos[1]) == Data([9]))
    }

    @Test func readingTheCardOnlyReads() async throws {
        let (camera, session) = try await session(files)
        let before = await camera.calls.count
        let photo = try await session.cardContents().photos[0]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = try await PhotoStore.save(photo.object, from: session, in: folder, as: "Morning_0001.CR3")
        #expect(try Data(contentsOf: copy) == Data(repeating: 7, count: 1_500_000))
        try await session.confirmStored(photo.object)
        let reading: Set<UInt16> = [CardOperation.getStorageIDs, CardOperation.getFolder, CardOperation.getObjectInfo,
                                    CanonOperation.getPartialObject]
        #expect(await camera.calls.dropFirst(before).allSatisfy { reading.contains($0.operation) })
    }

    @Test func anEmptyCardIsNotAnError() async throws {
        #expect(try await session([]).1.cardContents() == CardContents())
    }

    @Test func aDamagedListingIsNeverTakenForAShortOne() throws {
        var record = Data()
        for word: UInt32 in [2, 56, 1, 1, 0x3801, 0, 0, 10, 0, 0] { record.append(le: word) }
        record.append(Data("IMG_0001.JPG".utf8) + Data(count: 4))
        record.append(le: UInt32(1000))
        #expect(throws: CameraError.malformedReply) { try CardEntry.parse(record) }
        record[0] = 1
        #expect(try CardEntry.parse(record).map(\.name) == ["IMG_0001.JPG"])
        for length in 1..<record.count {
            #expect(throws: CameraError.malformedReply) { try CardEntry.parse(record.prefix(length)) }
        }
    }

    @Test func orientation() {
        var tiff = Data([0x49, 0x49, 42, 0])
        tiff.append(le: UInt32(8))
        for word: UInt16 in [1, 0x0112, 3, 1, 0, 6, 0, 0, 0] { tiff.append(le: word) }
        #expect(PhotoHeader.orientation(in: tiff) == 6) // CR2
        let exif = Data("Exif\0\0".utf8) + tiff
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE1, 0, UInt8(exif.count + 2)]) + exif + Data([0xFF, 0xDA, 0, 0])
        #expect(PhotoHeader.orientation(in: jpeg) == 6)
        func box(_ name: String, _ body: Data) -> Data {
            let size = body.count + 8
            return Data([0, 0, UInt8(size >> 8), UInt8(size & 255)]) + Data(name.utf8) + body
        }
        let cr3 = box("ftyp", Data(count: 16)) + box("moov", box("uuid", Data(count: 16) + box("CMT1", tiff)))
        #expect(PhotoHeader.orientation(in: cr3) == 6)
        #expect(PhotoHeader.orientation(in: Data()) == nil && PhotoHeader.orientation(in: cr3.prefix(60)) == nil)
    }

    @Test func times() {
        #expect(CardEntry.time("20261224T081500.0") == at("2026-12-24 08:15"))
        #expect(CardEntry.time("") == nil && CardEntry.time("20260024T081500") == nil)
        #expect(CameraClock.day(of: at("2026-01-02 23:59")) == "2026-01-02")
    }
}

@Suite struct MissedPhotosTests {
    private func file(_ name: String, _ seconds: Double) -> CardFile {
        CardFile(object: CameraObject(handle: 1, format: 0x3801, size: 5, name: name, isHeldForHost: false),
                 taken: Date(timeIntervalSince1970: seconds))
    }

    @Test func startsAfterTheLastPhotoThatArrived() {
        let card = [file("D.JPG", 40), file("OLD.JPG", 5), file("A.JPG", 10), file("C.JPG", 30), file("B.JPG", 20)]
        // The camera's clock is far off, but A came over the cable.
        let lostAt = Date(timeIntervalSince1970: 1_000_000)
        #expect(MissedPhotos.find(on: card, shot: ["A.JPG"], lostAt: lostAt) { $0.name == "C.JPG" }.map(\.name) == ["B.JPG", "D.JPG"])
    }

    @Test func goesByTheClockWithoutOne() {
        let card = [file("OLD.JPG", 100), file("NEW.JPG", 1000)]
        #expect(MissedPhotos.find(on: card, shot: [], lostAt: Date(timeIntervalSince1970: 1010)) { _ in false }.map(\.name) == ["NEW.JPG"])
    }
}
