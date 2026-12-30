import CameraSimulator
import Foundation
import Testing
@testable import CanonPTP
@testable import Ingest

/// "2026-12-24 08:15" by the camera's clock.
private func at(_ text: String) -> Date {
    PhotoHeader.time(text.filter(\.isNumber).prefix(8) + "T" + text.filter(\.isNumber).dropFirst(8) + "00")!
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

    /// The card of a second camera with photos from before the last import.
    @Test func judgesEachCameraByItself() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var log = CopyLog(file: folder.appendingPathComponent("copied.txt"))
        let first = file("3Q7A0001.JPG", "2026-12-24 12:00", handle: 1)
        try log.add(name: first.name, size: first.size, taken: first.taken, copy: folder)
        func shoot(_ name: String, _ time: String) -> CardShoot {
            CardShoot.shoots(from: CardShot.shots(from: [file(name, time, handle: 7)]), pause: nil)[0]
        }
        func advice(_ shoot: CardShoot) -> Advice { .on(shoot, copied: [], newest: log.newest(for: shoot), lastDay: "2026-12-24") }
        #expect(advice(shoot("3Q7A0002.JPG", "2026-12-24 09:00")) == .leftBehind)
        #expect(advice(shoot("3Q7A0003.JPG", "2026-12-24 13:00")) == .newSinceLastImport)
        #expect(advice(shoot("8R2C0001.CR3", "2026-12-24 09:00")) == .latestDay)
        #expect(advice(shoot("8R2C0001.CR3", "2026-12-20 09:00")) == .leftBehind)
        // Canon puts a line in front of Adobe RGB photos. It is still the same camera.
        #expect(log.newest(for: shoot("_Q7A0004.JPG", "2026-12-24 09:00")) == first.taken)
        // A movie may have a name of its own.
        #expect(log.newest(for: shoot("MVI_0005.MP4", "2026-12-24 09:00")) == first.taken)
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
        let fast = try await session.contents()
        #expect(fast.photos.map(\.name) == ["IMG_0001.CR3", "IMG_0002.JPG"] && fast.movies.map(\.name) == ["MVI_0003.MP4"])
        // The times are the camera's own, although the fast listing is in another zone.
        #expect(fast.photos.map(\.taken) == [at("2026-12-24 08:15"), at("2026-12-24 23:30")])
        #expect(fast.photos[0].size == 1_500_000)
        await camera.fail(CardOperation.getFolder, with: [0x2005])
        #expect(try await session.contents() == fast)
        #expect(try await session.thumbnail(of: fast.photos[1]) == Data([9]))
    }

    @Test func readingTheCardOnlyReads() async throws {
        let (camera, session) = try await session(files)
        let before = await camera.calls.count
        let photo = try await session.contents().photos[0]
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
        #expect(try await session([]).1.contents() == CardContents())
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

    private func box(_ name: String, _ body: Data) -> Data {
        let size = UInt32(body.count + 8)
        return Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: size >> $0) }) + Data(name.utf8) + body
    }

    /// A RAW as the camera writes it, with the picture for looking at it after the first 128 KB.
    private func raw(preview: Data, taken: String = "2026:12:24 08:15:00") -> Data {
        var tiff = Data([0x49, 0x49, 42, 0])
        tiff.append(le: UInt32(8))
        for word: UInt16 in [1, 0x9003, 2, 20, 0, 26, 0, 0, 0] { tiff.append(le: word) }
        tiff.append(Data(taken.utf8) + Data([0]))
        return box("ftyp", Data(count: 16)) + box("moov", box("uuid", Data(count: 16) + box("CMT2", tiff)))
            + box("uuid", Data(count: 200_000)) + box("uuid", PhotoHeader.previewID + Data(count: 32) + preview)
            + box("mdat", Data(repeating: 0xFF, count: 900_000))
    }

    @Test func aRAWShowsItsPictureWithoutBeingReadWhole() async throws {
        let picture = Data([0xFF, 0xD8, 0xFF, 1, 2, 3])
        let (camera, session) = try await session([.init(name: "IMG_0001.CR3", taken: at("2026-12-24 08:15"), data: raw(preview: picture))])
        let photo = try await session.contents().photos[0]
        let before = await camera.calls.count
        #expect(try await session.preview(of: photo).jpeg == picture)
        let asked = await camera.calls.dropFirst(before).map { Int($0.parameters[2]) }
        #expect(asked.reduce(0, +) < 140_000)
    }

    @Test func aMovieThatIsCutOffIsNoticed() async throws {
        let whole = box("ftyp", Data(count: 16)) + box("mdat", Data(count: 5000)) + box("moov", Data(count: 50))
        // The long form of a size, as in a movie of 5 GB whose size does not fit.
        let long = box("ftyp", Data(count: 16)) + Data([0, 0, 0, 1]) + Data("mdat".utf8) + Data([0, 0, 0, 1, 0x40, 0, 0, 0]) + Data(count: 5000)
        let (_, session) = try await session([.init(name: "A.MP4", taken: at("2026-12-24 08:15"), data: whole),
                                              .init(name: "B.MP4", taken: at("2026-12-24 08:16"), data: long),
                                              .init(name: "C.MP4", taken: at("2026-12-24 08:17"), data: whole.dropLast(10))])
        let movies = try await session.contents().movies
        var answers: [Bool] = []
        for movie in movies { answers.append(try await session.isWhole(movie: movie)) }
        #expect(answers == [true, false, false])
    }

    @Test func aCardInAReaderReadsLikeTheCamera() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("DCIM/100CANON", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = raw(preview: Data([0xFF, 0xD8, 0xFF, 9]))
        for (name, content) in [("IMG_0001.CR3", data), ("IMG_0002.JPG", Data([1, 2])), ("MVI_0003.MP4", Data([3])), ("notes.txt", Data([4]))] {
            let url = folder.appendingPathComponent(name)
            try content.write(to: url)
            // The camera was set nine hours ahead of this computer.
            let taken = CameraClock.local(at("2026-12-23 23:15"))
            try FileManager.default.setAttributes([.modificationDate: taken], ofItemAtPath: url.path)
        }
        let card = CardFolder(root: root)
        #expect(CardFolder.isCard(root) && !CardFolder.isCard(folder))
        let contents = try await card.contents()
        #expect(contents.photos.map(\.name) == ["IMG_0001.CR3", "IMG_0002.JPG"] && contents.movies.map(\.name) == ["MVI_0003.MP4"])
        #expect(contents.files.allSatisfy { $0.taken == at("2026-12-24 08:15") })
        #expect(Set(contents.files.map(\.id)).count == 3)
        let again = try await card.contents()
        #expect(again == contents)
        #expect(try await card.preview(of: contents.photos[0]).jpeg == Data([0xFF, 0xD8, 0xFF, 9]))

        let mac = root.appendingPathComponent("Mac"), other = root.appendingPathComponent("Drive")
        let copy = try await PhotoStore.save(contents.photos[0], from: card, in: mac, as: "Morning_0001.CR3")
        let second = try await PhotoStore.duplicate(copy, in: other)
        #expect(try Data(contentsOf: copy) == data)
        #expect(try Data(contentsOf: second) == data)
        // Again makes no third copy.
        #expect(try await PhotoStore.duplicate(copy, in: other).path == second.path)
        #expect(try FileManager.default.contentsOfDirectory(atPath: other.path) == ["Morning_0001.CR3"])
    }

    @Test func readsTheStarsThatTheCameraWrote() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        func big(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }) }
        func box(_ name: String, _ body: Data) -> Data { big(body.count + 8, 4) + Data(name.utf8) + body }
        func notes(_ rating: String) -> Data {
            Data("<?xpacket begin='' id='W5M0MpCehiHzreSzNTczkc9d'?><x:xmpmeta><rdf:Description \(rating)</x:xmpmeta>".utf8) + Data(repeating: 0x20, count: 9000)
        }
        let element = notes("xmlns:xmp='http://ns.adobe.com/xap/1.0/'><xmp:Rating>4</xmp:Rating>")
        let cr3 = box("ftyp", Data("crx ".utf8)) + box("moov", Data(count: 50_000)) + box("uuid", PhotoHeader.notesID + element) + box("mdat", Data(count: 900))
        let start = Data("http://ns.adobe.com/xap/1.0/\0".utf8), attribute = notes("xmp:Rating=\"2\"/>")
        func jpeg(_ notes: Data, after room: Int = 294) -> Data {
            Data([0xFF, 0xD8, 0xFF, 0xE1]) + big(room + 8, 2) + Data("Exif\0\0".utf8) + Data(count: room)
                + Data([0xFF, 0xE1]) + big(start.count + notes.count + 2, 2) + start + notes + Data([0xFF, 0xDA, 0, 2, 1, 2, 3])
        }
        // One entry, whose value is a text further back.
        let cr2 = Data("II".utf8) + Data([42, 0, 8, 0, 0, 0, 1, 0, 0xBC, 2, 1, 0, 0, 0x20, 0, 0, 0x40, 0, 0, 0, 0, 0, 0, 0]) + Data(count: 38) + element
        let files = ["A.CR3": cr3, "B.JPG": jpeg(attribute), "C.CR2": cr2, "S.ARW": cr2, "D.JPG": jpeg(notes("xmp:Rating=\"0\"/>")), "E.JPG": Data([0xFF, 0xD8, 1]),
                     // The notes begin far back, across the end of the first part that is read, or just at it.
                     "F.JPG": jpeg(attribute, after: 40_000), "G.JPG": jpeg(attribute, after: 8100), "H.JPG": jpeg(attribute, after: 8180)]
        for (name, data) in files { try data.write(to: root.appendingPathComponent(name)) }
        let card = CardFolder(root: root)
        var stars: [String: Int] = [:]
        for photo in try await card.contents().photos { stars[photo.name] = try await card.stars(of: photo) }
        #expect(stars == ["A.CR3": 4, "B.JPG": 2, "C.CR2": 4, "S.ARW": 4, "D.JPG": 0, "E.JPG": 0, "F.JPG": 2, "G.JPG": 2, "H.JPG": 2])
    }

    @Test func aCardThatMayNotBeReadIsNotTakenForAnEmptyOne() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let photos = root.appendingPathComponent("DCIM", isDirectory: true)
        func allow(_ rights: Int) throws { try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: photos.path) }
        defer { try? allow(0o755); try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        #expect(try await CardFolder(root: root).contents().photos.isEmpty)
        try allow(0)
        // Root may read everything, as in a container.
        guard getuid() != 0 else { return }
        await #expect(throws: (any Error).self) { try await CardFolder(root: root).contents() }
    }

    @Test func showsASonyRAWWithoutReadingItWhole() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        func little(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
        var file = Data("II".utf8) + little(42, 2) + little(8, 4) + little(3, 2)
        for (tag, type, value) in [(0x0112, 3, 8), (0x0201, 4, 60_000), (0x0202, 4, 5)] { file += little(tag, 2) + little(type, 2) + little(1, 4) + little(value, 4) }
        file += Data(count: 60_000 - file.count) + [0xFF, 0xD8, 7, 8, 9] + Data(count: 9000)
        try file.write(to: root.appendingPathComponent("DSC00001.ARW"))
        let card = CardFolder(root: root)
        let photo = try #require(try await card.contents().photos.first)
        let picture = try await card.preview(of: photo)
        #expect(picture.jpeg == Data([0xFF, 0xD8, 7, 8, 9]) && picture.orientation == 8)
        #expect(RawHold<CardFile>.isRaw(photo.name))
    }

    /// The Mac's own programs write the high byte first, and Canon the low one.
    @Test func bothByteOrders() throws {
        func number(_ value: Int, _ bytes: Int, _ isBig: Bool) -> Data {
            let low = (0..<bytes).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
            return Data(isBig ? low.reversed() : low)
        }
        for isBig in [false, true] {
            var tiff = Data((isBig ? "MM" : "II").utf8)
            func add(_ parts: (value: Int, bytes: Int)...) { for part in parts { tiff.append(number(part.value, part.bytes, isBig)) } }
            add((42, 2), (8, 4))
            // Two entries, the way up and where the second list is.
            add((2, 2), (0x0112, 2), (3, 2), (1, 4), (8, 2), (0, 2), (0x8769, 2), (4, 2), (1, 4), (38, 4), (76, 4))
            add((1, 2), (0x9003, 2), (2, 2), (20, 4), (56, 4), (0, 4))
            tiff.append(Data("2026:12:24 08:15:00\0".utf8))
            // The list for the small picture, and the picture.
            add((2, 2), (0x0201, 2), (4, 2), (1, 4), (106, 4), (0x0202, 2), (4, 2), (1, 4), (5, 4), (0, 4))
            tiff.append(Data([0xFF, 0xD8, 7, 8, 9]))
            let exif = Data("Exif\0\0".utf8) + tiff
            let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE1, 0, UInt8(exif.count + 2)]) + exif + Data([0xFF, 0xDA, 0, 0])
            #expect(PhotoHeader.taken(in: jpeg) == at("2026-12-24 08:15"))
            #expect(PhotoHeader.orientation(in: jpeg) == 8)
            #expect(PhotoHeader.thumbnail(inJPEG: jpeg) == Data([0xFF, 0xD8, 7, 8, 9]))
            #expect(PhotoHeader.thumbnail(inJPEG: jpeg.prefix(60)) == nil)
        }
    }

    /// Photos that went through a program that does not keep dates all have the date they were copied.
    @Test func aFolderWithLostDatesIsSortedByTheTimeInEachPhoto() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let taken = ["2026:12:21 08:10:00", "2026:12:22 14:40:30", "2026:12:23 16:00:00"]
        // The same on a card, where most dates are right and only a few photos were put back later.
        for folder in [root.appendingPathComponent("Photos"), root.appendingPathComponent("Card/DCIM/100CANON")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, time) in taken.enumerated() {
                let url = folder.appendingPathComponent("IMG_000\(index + 1).CR3")
                try raw(preview: Data([0xFF, 0xD8, 0xFF, 9]), taken: time).write(to: url)
                let copied = CameraClock.local(at("2026-12-24 10:00")).addingTimeInterval(Double(index))
                try FileManager.default.setAttributes([.modificationDate: copied], ofItemAtPath: url.path)
            }
        }
        for place in ["Photos", "Card"] {
            let photos = try await CardFolder(root: root.appendingPathComponent(place)).contents().photos
            #expect(photos.map(\.taken) == [at("2026-12-21 08:10"), at("2026-12-22 14:40").addingTimeInterval(30), at("2026-12-23 16:00")])
        }
    }

    #if canImport(Darwin)
    /// The part of a file that the Mac has in memory.
    private func partInMemory(_ file: URL) throws -> Double {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let size = Int(try handle.seekToEnd()), pages = (size + Int(getpagesize()) - 1) / Int(getpagesize())
        let map = try #require(mmap(nil, size, PROT_READ, MAP_SHARED, handle.fileDescriptor, 0))
        defer { munmap(map, size) }
        var states = [CChar](repeating: 0, count: pages)
        #expect(mincore(map, size, &states) == 0)
        return Double(states.filter { $0 & 1 == 1 }.count) / Double(pages)
    }

    /// What is still in memory is right even if the disk got it wrong, so it proves nothing.
    @Test func aCopyIsCheckedOnTheDiskAndNotInMemory() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let data = Data((0..<20_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try data.write(to: file)
        #expect(try partInMemory(file) > 0.9)
        var checksum = Checksum()
        checksum.add(data)
        #expect(try Checksum.of(file) == checksum)
        #expect(try partInMemory(file) < 0.1)
    }
    #endif

    @Test func checksumsDoNotDependOnTheParts() {
        let data = Data((0..<1000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        var whole = Checksum(), parts = Checksum(), damaged = Checksum()
        whole.add(data)
        var rest = data[...]
        for length in [1, 2, 9, 0, 300, 5] { parts.add(Data(rest.prefix(length))); rest = rest.dropFirst(length) }
        parts.add(Data(rest))
        #expect(whole == parts)
        var other = data
        other[500] ^= 1
        damaged.add(other)
        #expect(whole != damaged)
        var short = Checksum()
        short.add(data.dropLast())
        #expect(whole != short)
    }

    @Test func times() {
        #expect(PhotoHeader.time("20261224T081500.0") == at("2026-12-24 08:15"))
        #expect(PhotoHeader.time("") == nil && PhotoHeader.time("20260024T081500") == nil)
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

    /// After 9999 photos the camera begins again at 0001. In a long shoot the new ones were taken for the first ones, and left out.
    @Test func findsAPhotoWhoseNameWasUsedBefore() {
        func name(_ number: Int) -> String { String(format: "IMG_%04d.JPG", (number - 1) % 9999 + 1) }
        var recent = RecentNames()
        for number in 1...10_050 { recent.insert(name(number)) }
        #expect((2000...4000).contains(recent.names.count) && recent.names.contains(name(10_050)))
        let card = (1...10_060).map { file(name($0), Double($0) * 10) }
        let missed = MissedPhotos.find(on: card, shot: recent.names, lostAt: Date(timeIntervalSince1970: 100_505)) { _ in false }
        #expect(missed.map(\.name) == (10_051...10_060).map(name))
    }

    /// A movie or RAW whose parts claim to be endless ended the app.
    @Test func readsADamagedCard() async throws {
        let card = FileManager.default.temporaryDirectory.appendingPathComponent("card \(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: card) }
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        let start = Data([0, 0, 0, 16]) + Data("ftypcrx ".utf8) + Data(count: 4)
        let endless = Data([0, 0, 0, 1]) + Data("free".utf8) + Data([0x7F]) + Data(repeating: 0xFF, count: 7) + Data(count: 100)
        for name in ["IMG_0001.CR3", "MVI_0002.MP4"] { try (start + endless).write(to: card.appendingPathComponent(name)) }
        let source = CardFolder(root: card), files = try await source.contents().files
        #expect(files.count == 2)
        for file in files {
            #expect(try await source.stars(of: file) == 0)
            #expect(try await !source.isWhole(movie: file))
            if !file.isMovie { await #expect(throws: (any Error).self) { try await source.preview(of: file) } }
        }
    }
}

@Suite struct RawHoldTests {
    @Test func aRawStaysOnlyIfItsJPEGIsSafe() {
        var hold = RawHold<String>()
        #expect(RawHold<String>.isRaw("IMG_0001.CR3") && !RawHold<String>.isRaw("IMG_0001.JPG") && !RawHold<String>.isRaw("IMG_0001.HIF"))
        // Either file can come first.
        #expect(!hold.hold("raw 1", of: "1") && hold.jpegIsSafe("1") == "raw 1" && hold.isEmpty)
        #expect(hold.jpegIsSafe("2") == nil && hold.hold("raw 2", of: "2"))
        // A JPEG counts for one RAW only.
        #expect(!hold.hold("raw 2 again", of: "2") && hold.release("2") == "raw 2 again" && hold.release("2") == nil)
        _ = (hold.hold("raw 3", of: "3"), hold.hold("raw 4", of: "4"))
        #expect(hold.releaseAll() == ["raw 3", "raw 4"] && hold.isEmpty)
    }
}

@Suite struct LeftoverTests {
    @Test func onlyOldUnfinishedFilesOfTheAppGo() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = ".\(UUID().uuidString).partial", new = ".\(UUID().uuidString).partial"
        let others = [".mine.partial", "\(UUID().uuidString).partial", "2026.12.24_Pears_0001.CR3"]
        for name in [old, new] + others { try Data([1]).write(to: folder.appendingPathComponent(name)) }
        for name in [old] + others {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -200_000)], ofItemAtPath: folder.appendingPathComponent(name).path)
        }
        PhotoStore.clearLeftovers(in: folder)
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: folder.path)) == Set([new] + others))
    }
}
