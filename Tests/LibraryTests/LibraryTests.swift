import Foundation
import Shoots
import Testing
@testable import Library

@Suite struct LibraryTests {
    private func withFolder(_ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true).resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try body(root)
    }

    private func write(_ path: String, in root: URL, _ data: Data = Data([1])) throws {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    @Test func findsShootsByTheirFolders() throws {
        try withFolder { root in
            for path in ["2026.12.24 Winter still life/Pears/a_0001.CR3", "2026.12.24/IMG_1.JPG", "2026.11.02 Zoë & Co/x.jpg",
                         "2026/2026-12-20 Older/b.CR2", "Untitled folder/c.jpg", ".hidden/d.jpg", "2026.13.45 No date/e.jpg"] {
                try write(path, in: root)
            }
            let shoots = ShootFolder.list(in: root)
            #expect(shoots.map(\.name) == ["", "Winter still life", "Older", "Zoë & Co", "2026.13.45 No date", "Untitled folder"])
            #expect(shoots.map(\.day) == ["2026-12-24", "2026-12-24", "2026-12-20", "2026-11-02", nil, nil])
            #expect(shoots[0].title == "Without a Shoot" && shoots[5].year == "Other Folders")
        }
    }

    #if os(macOS)
    /// Only where the app runs: going past a folder without looking into it works differently on Linux.
    @Test func opensAnyFolder() throws {
        try withFolder { root in
            func picked(_ folder: String) -> [String] { ShootFolder.picked(root.appendingPathComponent(folder)).map(\.title) }
            for path in ["Trip/IMG_1.JPG", "Trip/Day 2/IMG_2.JPG", "Card/100CANON/a.CR3", "Card/101CANON/b.CR3", "2026.12.24 Pears/Bowl/c.jpg",
                         "Work/2026.12.20 Cups/d.jpg", "Work/2025/2025.01.02 Plates/e.jpg", "Work/notes.txt",
                         "Mixed/2026.12.20 Cups/f.jpg", "Mixed/loose.jpg", "Mixed/Phone/g.jpg"] {
                try write(path, in: root)
            }
            // Photos of any name, right in the folder or deeper, are one folder with sets.
            #expect(picked("Trip") == ["Trip"] && picked("Card") == ["Card"] && picked("2026.12.24 Pears") == ["Pears"])
            #expect(ShootFolder(folder: root.appendingPathComponent("Card")).photos().count == 2)
            // A folder of shoots shows these, and itself only if there is more in it.
            #expect(picked("Work") == ["Cups", "Plates"] && picked("Mixed") == ["Cups", "Mixed"])
            let mixed = ShootFolder.picked(root.appendingPathComponent("Mixed"))
            #expect(mixed[1].inside(mixed) == [mixed[0]])
            #expect(mixed[1].photos(outside: [mixed[0]]).map(\.name).sorted() == ["g", "loose"], "No photo is listed twice")
            // Also if there is nothing in it, so that it can say so.
            try FileManager.default.createDirectory(at: root.appendingPathComponent("Empty"), withIntermediateDirectories: true)
            #expect(picked("Empty") == ["Empty"] && !ShootFolder(folder: root.appendingPathComponent("Empty")).hasPhotos())
        }
    }
    #endif

    @Test func standsByDayAndThenByShoot() {
        func shoot(_ name: String) -> ShootFolder { ShootFolder(folder: URL(fileURLWithPath: "/p/\(name)")) }
        func photo(_ name: String, _ time: String) -> PhotoRecord {
            var facts = PhotoFacts()
            facts.taken = ISO8601DateFormatter().date(from: time + ":00Z")
            return PhotoRecord(id: URL(fileURLWithPath: "/p/" + name), files: [], size: 1, modified: Date(timeIntervalSince1970: 0), facts: facts)
        }
        // In the order the shoots are listed: newest day first, and by name. The last one is a folder without a date.
        let parts = [("2026.12.24 Apples", [photo("a1", "2026-12-24T09:00"), photo("a2", "2026-12-24T09:10")]),
                     ("2026.12.24 Pears", [photo("p1", "2026-12-24T15:00"), photo("p2", "2026-12-25T00:10")]), ("2026.12.24 Plums", []),
                     ("2026.12.20 Cups", [photo("c1", "2026-12-20T12:00")]),
                     ("Phone", [photo("f1", "2026-12-20T08:00"), photo("f2", "2026-12-24T12:00"), photo("f3", "2026-12-24T12:05")])]
            .flatMap { DayPart.parts($0.1, of: shoot($0.0)) }
        func list(_ order: DayPart.Order) -> [String] { DayPart.sorted(parts, order).map { "\($0.day.suffix(2)) \($0.shoot.name) \($0.photos.count)" } }
        // Past midnight the shoot goes on under its own day.
        #expect(list(.newest) == ["24 Pears 2", "24 Phone 2", "24 Apples 2", "20 Cups 1", "20 Phone 1"])
        #expect(list(.oldest) == ["20 Phone 1", "20 Cups 1", "24 Apples 2", "24 Phone 2", "24 Pears 2"])
        #expect(list(.asListed) == ["24 Apples 2", "24 Pears 2", "24 Phone 2", "20 Cups 1", "20 Phone 1"])
    }

    @Test func pairsRawAndJPEG() throws {
        try withFolder { root in
            for path in ["RAW/a_0001.CR3", "JPEG/a_0001.JPG", "Pears/a_0002.CR3", "Pears/a_0002.JPG", "Pears/RAW/a_0003.CR2", "Pears/notes.txt"] {
                try write("2026.12.24 Shoot/" + path, in: root)
            }
            let shoot = try #require(ShootFolder.list(in: root).first)
            let photos = shoot.photos().sorted { $0.name < $1.name }
            #expect(photos.map(\.name) == ["a_0001", "a_0002", "a_0003"])
            #expect(photos.map(\.kind) == ["RAW + JPEG", "RAW + JPEG", "RAW"])
            #expect(photos.map { shoot.set(of: $0.id) } == ["", "Pears", "Pears"])
            #expect(photos[0].shown?.pathExtension == "CR3" && photos[0].finished?.pathExtension == "JPG" && photos[0].size == 2)
            #expect(photos[2].shown?.pathExtension == "CR2" && photos[2].finished?.pathExtension == "CR2")
        }
    }

    @Test func showsTheRawOfAPair() {
        func shown(_ files: String...) -> String? {
            PhotoRecord(id: URL(fileURLWithPath: "/a"), files: files.map { URL(fileURLWithPath: "/\($0)") }, size: 1, modified: Date()).shown?.lastPathComponent
        }
        #expect(shown("a.JPG", "a.CR3") == "a.CR3" && shown("a.CR2", "a.JPG") == "a.CR2")
        #expect(shown("a.JPG") == "a.JPG" && shown("a.HIF") == "a.HIF" && shown() == nil)
        // It would have to be developed first.
        #expect(shown("a.NEF", "a.JPG") == "a.JPG" && shown("a.NEF") == "a.NEF")
    }

    /// As on 2026-12-24, when the camera announced every file twice.
    @Test func listsAPhotoSavedTwiceOnce() throws {
        try withFolder { root in
            let raw = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 / 7) })
            var other = raw
            other[10] ^= 1
            for (name, data) in [("a_1.CR3", raw), ("a_1.JPG", Data([1, 2])), ("a_1-2.CR3", raw), ("a_1-2.JPG", Data([1, 2])),
                                 // Another photo that only has the name and the size in common, and one whose JPEG differs.
                                 ("b_1.CR3", raw), ("b_1-2.CR3", other), ("c_1.CR3", raw), ("c_1.JPG", Data([1])), ("c_1-2.CR3", raw), ("c_1-2.JPG", Data([2])),
                                 // Names that only look like it.
                                 ("d-2.JPG", Data([1])), ("e.JPG", Data([1])), ("e-1.JPG", Data([1])), ("e-x.JPG", Data([1]))] as [(String, Data)] {
                try write("2026.12.24/" + name, in: root, data)
            }
            let photos = try #require(ShootFolder.list(in: root).first).photos()
            #expect(photos.map(\.name).sorted() == ["a_1", "b_1", "b_1-2", "c_1", "c_1-2", "d-2", "e", "e-1", "e-x"])
            #expect(photos.first { $0.name == "a_1" }?.files.count == 2)
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path + "/2026.12.24").count == 14, "Nothing is ever deleted")
        }
    }

    @Test func remembersFacts() throws {
        try withFolder { root in
            let shoot = ShootFolder(folder: root.appendingPathComponent("2026.12.24 Shoot"))
            let cache = FactsCache(place: root.appendingPathComponent("cache"))
            #expect(cache.entries(of: shoot).isEmpty)
            let file = shoot.folder.appendingPathComponent("a_0001")
            let entry = FactsCache.Entry(size: 5, modified: Date(timeIntervalSince1970: 100), facts: PhotoFile(SampleFiles.cr3()).facts,
                                         check: PhotoCheck(faces: [.init(area: .init(x: 0, y: 0, width: 1, height: 1), eyes: nil, sharpness: 3)], sharpness: 3, sharpest: 4))
            try cache.save([file: entry], of: shoot)
            #expect(cache.entries(of: shoot) == [file: entry])
            #expect(cache.entries(of: ShootFolder(folder: root.appendingPathComponent("Another"))).isEmpty)
        }
    }

    // MARK: Groups

    private func photo(_ name: String, at seconds: Double?, camera: String = "Canon EOS R5", folder: String = "/shoot") -> PhotoRecord {
        var facts = PhotoFacts()
        facts.taken = seconds.map { Date(timeIntervalSince1970: 1_798_107_330 + $0) }
        facts.camera = camera
        facts.iso = 800
        facts.aperture = 1.8
        facts.focalLength = 85
        facts.shutter = 1.0 / 250
        return PhotoRecord(id: URL(fileURLWithPath: folder).appendingPathComponent(name), files: [URL(fileURLWithPath: "\(folder)/\(name).CR3")],
                           size: 1, modified: Date(timeIntervalSince1970: 0), facts: facts)
    }

    @Test func groupsBursts() {
        let photos = [0, 0.05, 0.1, 3, 10, 10.5, 11, 11.4].enumerated().map { photo("p\($0)", at: $1) }
        let groups = PhotoGroups(photos, pause: 1)
        #expect(groups.groups == [0..<3, 3..<4, 4..<8])
        #expect(groups.group(of: 5) == 4..<8 && groups.number(of: 3) == 1 && groups.group(of: 8) == nil)
        #expect(groups.jump(from: 1, 1) == 3 && groups.jump(from: 5, -1) == 3 && groups.jump(from: 5, 1) == nil)
        #expect(PhotoGroups(photos, pause: nil).groups.count == 8 && PhotoGroups([], pause: 1).groups.isEmpty)
        #expect(PhotoGroups(photos, pause: 1, different: { _, next in next == 6 }).groups == [0..<3, 3..<4, 4..<6, 6..<8])
        // Two cameras, two sets, or no time from the camera.
        #expect(PhotoGroups([photo("a", at: 0), photo("b", at: 0, camera: "Canon EOS R5 C")], pause: 1).groups.count == 2)
        #expect(PhotoGroups([photo("a", at: 0), photo("b", at: 0, folder: "/shoot/Pears")], pause: 1).groups.count == 2)
        #expect(PhotoGroups([photo("a", at: nil), photo("b", at: nil)], pause: 1).groups.count == 2)
    }

    // MARK: Search

    @Test func searches() {
        let shoot = ShootFolder(folder: URL(fileURLWithPath: "/photos/2026.12.24 Café still life"))
        let photo = photo("Cafe_Pears_0012", at: 0, folder: "/photos/2026.12.24 Café still life/Pears")
        let marks = PhotoMarks(flag: .pick, stars: 3, color: .red)
        func finds(_ text: String) -> Bool { SearchText(text).matches(photo, marks: marks, in: shoot) }
        for text in ["", "cafe", "PEARS 0012", "r5", "\"still life\"", "\u{201C}still life\u{201D}", "iso:800", "iso>400", "iso>=800", "iso:400-1600", "f:1.8", "f<2.8",
                     "f:f/1.8", "mm:70-200", "s:1/250", "s<1/100", "stars>=3", "is:pick", "color:red", "type:raw", "type:cr3", "date:2026.12",
                     "date:2026-12-24", "camera:r5", "name:0012", "shoot:cafe", "shoot:\"still life\"", "set:pears", "iso>", "lens:", "-is:", "-lens:35", "-apples", "-is:reject", "-type:jpeg"] {
            #expect(finds(text), "\(text)")
        }
        for text in ["apples", "cafe apples", "\"life still\"", "iso>800", "iso<800", "f>2", "mm:35", "stars:2", "stars>3", "is:reject", "is:unrated",
                     "color:blue", "type:jpeg", "date:2026.11", "camera:r6", "name:pears_0013", "shoot:0012", "-pears", "s>1/250"] {
            #expect(!finds(text), "\(text)")
        }
        #expect(!SearchText("is:pick stars>2").needsFacts && SearchText("iso>100").needsFacts)
    }

    @Test func filters() {
        let photo = photo("a", at: 0)
        func shows(_ marks: PhotoMarks, _ change: (inout PhotoFilter) -> Void) -> Bool {
            var filter = PhotoFilter()
            change(&filter)
            return filter.matches(photo, marks: marks, in: nil)
        }
        #expect(shows(PhotoMarks()) { _ in } && shows(PhotoMarks()) { $0.onlyUnrated = true } && shows(PhotoMarks(color: .red)) { $0.onlyUnrated = true })
        #expect(!shows(PhotoMarks(stars: 1)) { $0.onlyUnrated = true } && !shows(PhotoMarks(flag: .reject)) { $0.onlyUnrated = true })
        #expect(shows(PhotoMarks(flag: .pick)) { $0.flags = [.pick, .unflagged] } && !shows(PhotoMarks(flag: .reject)) { $0.flags = [.pick, .unflagged] })
        #expect(shows(PhotoMarks(stars: 4)) { $0.minimumStars = 3 } && !shows(PhotoMarks(stars: 2)) { $0.minimumStars = 3 })
        #expect(shows(PhotoMarks(color: .red)) { $0.colors = [.red, .blue] } && !shows(PhotoMarks()) { $0.colors = [.red] })
        #expect(shows(PhotoMarks()) { $0.kind = .raw } && !shows(PhotoMarks()) { $0.kind = .both } && !shows(PhotoMarks()) { $0.onlyWithRemarks = true })
    }

    // MARK: Checks

    /// A fine pattern, blurred by averaging over a number of pixels.
    private func picture(blur: Int, noise: Int = 0) -> GrayPicture {
        let size = 256
        func pattern(_ x: Int, _ y: Int) -> Int { (x / 5 + y / 7) % 2 == 0 ? 60 : 190 }
        var levels = [UInt8]()
        for y in 0..<size {
            for x in 0..<size {
                var sum = 0
                for step in 0...blur { sum += pattern(x + step, y) }
                levels.append(UInt8(min(max(sum / (blur + 1) + (noise > 0 ? (x * 7 + y * 13) % noise : 0), 0), 255)))
            }
        }
        return GrayPicture(width: size, height: size, levels: levels)
    }

    @Test func measuresSharpness() {
        let steps = [0, 1, 3, 6].compactMap { picture(blur: $0).sharpness() }
        #expect(steps.count == 4 && steps == steps.sorted(by: >) && steps[0] > 1.5 * steps[2])
        let flat = GrayPicture(width: 64, height: 64, levels: (0..<4096).map { UInt8(120 + $0 % 3) })
        #expect(flat.sharpness() == nil)
        #expect((picture(blur: 0).sharpness(in: .init(x: 0.4, y: 0.4, width: 0.2, height: 0.2)) ?? 0) > 0)
        #expect(picture(blur: 0).sharpness(in: .init(x: 1.4, y: 0.4, width: 0.2, height: 0.2)) == nil)
        let white = GrayPicture(width: 10, height: 10, levels: (0..<100).map { $0 < 30 ? 255 : 100 })
        #expect(white.burnt() == 0.3 && white.burnt(in: .init(x: 0, y: 0, width: 1, height: 0.3)) == 1)
    }

    /// A disc before a plain wall, its edge as wide as given.
    private func disc(edge: Double, radius: Double = 200) -> GrayPicture {
        let (width, height) = (1200, 800)
        let levels = (0..<width * height).map { i -> UInt8 in
            let away = hypot(Double(i % width) - 600, Double(i / width) - 400) - radius
            return UInt8(60 + 120 * min(max(0.5 - away / edge, 0), 1))
        }
        return GrayPicture(width: width, height: height, levels: levels)
    }

    @Test func plainPicturesAreNotCalledSoft() throws {
        func remarks(_ picture: GrayPicture) -> [PhotoCheck.Remark] { PhotoCheck(sharpness: picture.sharpness(), sharpest: picture.sharpness()).remarks() }
        #expect(remarks(disc(edge: 1)).isEmpty)
        #expect(remarks(disc(edge: 40)) == [.soft])
        // A few specks say nothing about the rest.
        #expect(disc(edge: 1, radius: 12).sharpness() == nil && remarks(disc(edge: 40, radius: 12)).isEmpty)
    }

    @Test func smilingEyesCountAsOpen() {
        func isShut(_ eyes: Double, _ smile: Double?) -> Bool { PhotoCheck.Face(area: .init(x: 0.4, y: 0.4, width: 0.2, height: 0.2), eyes: eyes, sharpness: 20, smile: smile).hasClosedEyes }
        #expect(isShut(0.14, nil) && isShut(0.14, 0.84) && isShut(0.14, 0.9) && !isShut(0.15, 0.84))
        // The limit slides with the smile, so that a slightly wider one does not turn it around.
        #expect(!isShut(0.14, 0.99) && isShut(0.12, 0.99))
        #expect(!isShut(0.12, 1.13) && isShut(0.1, 1.05) && isShut(0.1, 1.3))
    }

    @Test func remarksOnlyOnClearCases() {
        let area = PhotoFacts.Area(x: 0.4, y: 0.4, width: 0.2, height: 0.2)
        func face(_ eyes: Double?, _ sharpness: Double = 20) -> PhotoCheck.Face { .init(area: area, eyes: eyes, sharpness: sharpness) }
        #expect(PhotoCheck(faces: [face(0.3)], sharpness: 20, sharpest: 25).remarks(comparedTo: 24).isEmpty)
        #expect(PhotoCheck(faces: [face(nil)], sharpness: 20, sharpest: 25).remarks().isEmpty)
        #expect(PhotoCheck(faces: [face(0.3), face(0.08)], sharpness: 20, sharpest: 25).remarks() == [.closedEyes])
        #expect(PhotoCheck(sharpness: 8, sharpest: 20).remarks(comparedTo: 20) == [.softer])
        #expect(PhotoCheck(sharpness: 4, sharpest: 20).remarks() == [.focusElsewhere])
        #expect(PhotoCheck(sharpness: 1, sharpest: 2).remarks() == [.soft])
        #expect(PhotoCheck(sharpness: 20, sharpest: 20, burnt: 0.3).remarks() == [.burnt])
        // Too little detail to judge: nothing is said, unless the others of the group show it sharp.
        #expect(PhotoCheck(sharpness: nil, sharpest: nil).remarks().isEmpty && PhotoCheck(sharpness: nil, sharpest: nil).remarks(comparedTo: 8).isEmpty)
        #expect(PhotoCheck(sharpness: nil, sharpest: nil).remarks(comparedTo: 20) == [.softer])
        #expect(PhotoCheck(sharpness: nil, sharpest: 20).remarks(comparedTo: 20).isEmpty)
        #expect(PhotoCheck.best(of: [PhotoCheck(sharpness: nil, sharpest: nil), PhotoCheck(sharpness: nil, sharpest: nil)]) == nil)
        let blink = PhotoCheck(faces: [face(0.05)], sharpness: 22, sharpest: 25), good = PhotoCheck(faces: [face(0.3)], sharpness: 18, sharpest: 25)
        #expect(PhotoCheck.best(of: [blink, good]) == 1 && PhotoCheck.best(of: [good, nil]) == nil && PhotoCheck.best(of: [good]) == nil)
    }
}
