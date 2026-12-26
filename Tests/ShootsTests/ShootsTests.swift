import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Testing
@testable import Shoots

struct ShootsTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    private func shoot(_ name: String = "Winter still life", set: String = "Pears",
                       separatesRaw: Bool = false) -> Shoot {
        Shoot(name: name, set: set, day: "2026-12-24", root: root, separatesRaw: separatesRaw)
    }

    private func write(_ place: Place) throws {
        try FileManager.default.createDirectory(at: place.folder, withIntermediateDirectories: true)
        try Data().write(to: place.folder.appendingPathComponent(place.fileName))
    }

    private func path(_ place: Place) -> String {
        place.folder.appendingPathComponent(place.fileName).path.replacingOccurrences(of: root.path + "/", with: "")
    }

    @Test func namesFilesLikeTheFolder() {
        var names = PhotoNames()
        #expect(path(names.place(for: "IMG_0412.CR3", in: shoot(), source: "R5"))
            == "2026.12.24 Winter still life/Pears/2026.12.24_Winter still life_0412.CR3")
        #expect(path(names.place(for: "IMG_0413.CR3", in: shoot(set: ""), source: "R5"))
            == "2026.12.24 Winter still life/2026.12.24_Winter still life_0413.CR3")
        #expect(names.place(for: "IMG_0414.CR3", in: shoot("a/b"), source: "R5").fileName == "2026.12.24_a-b_0414.CR3")
        #expect(names.place(for: "IMG_0415.CR3", in: shoot(" "), source: "R5").fileName == "2026.12.24_0415.CR3")
        let day = root.appendingPathComponent("2026.12.24", isDirectory: true)
        #expect(path(names.place(for: "IMG_0416.JPG", day: "2026-12-24", in: day, source: "R5")) == "2026.12.24/2026.12.24_0416.JPG")
        #expect(["IMG_0156", "5D3A0156", "12345678", "DSC00123", "IMG_12345", "x_001"].map(PhotoNames.number) == ["0156", "0156", "5678", "0123", "12345", "0001"])
        #expect(["harbor", "IMG_0156-2", "..", "a:1"].map(PhotoNames.number) == ["harbor", "IMG_0156-2", "0000", "a-1"])
    }

    @Test func rawAndJPEGShareAName() {
        var names = PhotoNames()
        let split = shoot(separatesRaw: true)
        let jpeg = names.place(for: "IMG_0001.JPG", in: split, source: "R5")
        // The set changes while the RAW is still on its way.
        let raw = names.place(for: "IMG_0001.CR3", in: shoot(set: "Plums", separatesRaw: true), source: "R5")
        #expect(jpeg.fileName == "2026.12.24_Winter still life_0001.JPG" && raw.fileName == "2026.12.24_Winter still life_0001.CR3")
        #expect(jpeg.folder.lastPathComponent == "JPEG" && raw.folder.lastPathComponent == "RAW")
        #expect(jpeg.folder.deletingLastPathComponent() == raw.folder.deletingLastPathComponent())
    }

    @Test func namesFromParts() {
        func filled(_ pattern: String, _ values: [NameToken: String]) -> String { NamePattern(pattern).filled { values[$0] ?? "" } }
        #expect(NamePattern("{date}_{shoot} by {me}{").pieces == [.token(.date), .text("_"), .token(.shoot), .text(" by {me}{")])
        // What is empty takes its separator along.
        #expect(filled("{date}_{shoot}_{number}", [.date: "D", .number: "1"]) == "D_1" && filled("{date}_{shoot}_{number}", [.shoot: "S", .number: "1"]) == "S_1")
        #expect(filled("{date}_{shoot}", [.date: "D"]) == "D" && filled("{shoot}_Studio", [:]) == "Studio" && filled("{date}_Studio", [.date: "D"]) == "D_Studio")
        #expect(filled("{shoot}/{iso}: x", [.shoot: "a/b", .iso: "ISO100"]) == "a-b-ISO100- x" && filled("{set}", [:]).isEmpty)
        #expect(NamePattern("{shoot}").tellsPhotosApart == false && NamePattern("{shoot}{counter}").tellsPhotosApart)
        let day = Date(timeIntervalSince1970: 1_798_122_605)
        let details = NameDetails(taken: day, camera: "Canon EOS R5", iso: 400, shutter: 1 / 250, aperture: 2.8)
        #expect([NameToken.time, .hours, .minutes, .seconds, .camera, .iso, .shutter, .aperture].map(details.text)
            == ["14.30.05", "14", "30", "05", "EOS R5", "ISO400", "1-250s", "f2.8"])
        #expect(NameDetails(shutter: 30, aperture: 8).text(.shutter) == "30s" && NameDetails(shutter: 0.5).text(.shutter) == "0.5s")
        for token in NameToken.allCases { #expect(NameDetails().text(token) == "" && NamePattern(token.text).tokens == [token]) }
    }

    @Test func foldersAlwaysStartWithTheDate() throws {
        var naming = Naming(), pears = shoot("Pears")
        let began = Date(timeIntervalSince1970: 1_798_122_605)
        naming.folder = NamePattern("{time} {shoot} {camera}")
        pears.nameFolder(by: naming, began: began, camera: "Canon EOS R5")
        #expect(pears.folderTitle == "2026.12.24 14.30.05 Pears EOS R5" && pears.title == "Pears")
        #expect(try JSONDecoder().decode(Shoot.self, from: JSONEncoder().encode(pears)).folder == pears.folder)
        naming.folder = NamePattern("")
        pears.nameFolder(by: naming, began: began, camera: nil)
        #expect(pears.folderTitle == "2026.12.24 Pears", "A folder is never named by the date alone, which is where photos without a shoot go")
    }

    @Test func aNameFromThePhotoIsTheSameForBothFiles() {
        var naming = Naming()
        naming.file = NamePattern("{shoot}_{iso}_{counter}")
        var names = PhotoNames(naming: naming)
        let place = { (names: inout PhotoNames, file: String) in names.place(for: file, in: self.shoot("Pears"), source: "R5") }
        let first = (place(&names, "IMG_0001.JPG"), place(&names, "IMG_0001.CR3")), second = place(&names, "IMG_0002.JPG")
        #expect(first.0.slot != nil && first.0.slot == first.1.slot && second.slot != first.0.slot)
        // The second photo arrives first, and the RAW does not say what the JPEG did.
        #expect(names.name(of: second, NameDetails(iso: 200)) == "Pears_ISO200_0002.JPG")
        #expect(names.name(of: first.0, NameDetails(iso: 100)) == "Pears_ISO100_0001.JPG" && names.name(of: first.1, NameDetails()) == "Pears_ISO100_0001.CR3")
        #expect(place(&names, "IMG_0002.CR3").fileName == "Pears_ISO200_0002.CR3", "Its name is settled already")
        #expect(names.next == 3)
        // The same name for all.
        names.naming.file = NamePattern("{shoot}")
        #expect(["IMG_0003.JPG", "IMG_0004.JPG", "IMG_0004.CR3", "IMG_0005.JPG"].map { place(&names, $0).fileName } == ["Pears.JPG", "Pears-2.JPG", "Pears-2.CR3", "Pears-3.JPG"])
    }

    @Test func countsThroughAllShootsOrInEach() {
        var names = PhotoNames()
        names.naming.file = NamePattern("{counter}")
        (names.naming.counterStart, names.naming.counterDigits) = (5, 3)
        func name(_ file: String, _ shoot: Shoot) -> String { names.place(for: file, in: shoot, source: "").fileName }
        let (pears, plums) = (shoot("Pears"), shoot("Plums"))
        #expect([name("A_0001.JPG", pears), name("A_0002.JPG", plums)] == ["005.JPG", "006.JPG"])
        names.naming.restartsInEachShoot = true
        #expect([name("A_0003.JPG", pears), name("A_0004.JPG", pears), name("A_0005.JPG", plums)] == ["005-2.JPG", "006.JPG", "005.JPG"])
        var later = PhotoNames(naming: names.naming, next: names.next, nextInShoot: names.nextInShoot)
        #expect(later.upcoming(in: pears.folder) == 7 && later.upcoming(in: shoot("New").folder) == 5)
        later.restartCounter()
        #expect(later.upcoming(in: pears.folder) == 5)
    }

    @Test func showsTheNextName() {
        var names = PhotoNames()
        func next(_ newest: String? = nil) -> String {
            names.preview(in: shoot("Pears"), day: "", folder: root, source: "R5", newest: newest, details: NameDetails(iso: 100))
        }
        #expect(next() == "2026.12.24_Pears_XXXX" && next("IMG_0155.CR3") == "2026.12.24_Pears_0156")
        _ = names.place(for: "IMG_9999.JPG", in: shoot("Pears"), source: "R5")
        #expect(next("IMG_0155.CR3") == "2026.12.24_Pears_0001")
        names.naming.file = NamePattern("{file} {iso} {counter}")
        #expect(next("IMG_0155.CR3") == "IMG_0001 ISO100 0001")
        #expect(names.preview(in: nil, day: "2026-12-25", folder: root, source: "", newest: nil, details: NameDetails()) == "IMG_XXXX 0001")
    }

    @Test func aRepeatedNumberKeepsThePairTogether() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        // Only a JPEG with this number is there, in another set and from an earlier start of the app.
        try write(Place(folder: shoot(set: "Plums").setFolder, fileName: "2026.12.24_Winter still life_0001.jpg", shoot: nil))
        var names = PhotoNames()
        func name(_ file: String, _ source: String, _ photo: String? = nil) -> String {
            String(names.place(for: file, in: shoot(), source: source, photo: photo).fileName.dropFirst("2026.12.24_Winter still life_".count))
        }
        #expect([name("IMG_0001.CR3", "R5"), name("IMG_0001.JPG", "R5")] == ["0001-2.CR3", "0001-2.JPG"])
        // A second camera, whose RAW has another ending.
        #expect([name("IMG_0001.CR2", "5DS R"), name("IMG_0001.JPG", "5DS R")] == ["0001-3.CR2", "0001-3.JPG"])
        // After 9999 the camera gives the same name again.
        #expect(name("IMG_0001.JPG", "R5") == "0001-4.JPG")
        // Two folders on one card.
        #expect([name("IMG_0009.CR3", "Card", "1"), name("IMG_0009.JPG", "Card", "2"), name("IMG_0009.JPG", "Card", "1")] == ["0009.CR3", "0009-2.JPG", "0009.JPG"])
        // Once files are gone from the disk, their names are free.
        try FileManager.default.removeItem(at: root)
        names.reread()
        #expect(name("IMG_0001.JPG", "Card") == "0001.JPG")
    }

    @Test func notesGoBesideTheRaw() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = PhotoNotes(creator: "A <B>", copyright: "© {year} A & B", caption: "{set} of {shoot}\n", keywords: "fruit, Pears,, pears ,wood")
        #expect(notes.keywordList == ["fruit", "Pears", "wood"] && !notes.isEmpty && PhotoNotes(caption: "  ").isEmpty)
        let folder = shoot().setFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(try notes.write(beside: folder.appendingPathComponent("a.CR3"), in: shoot()) != nil)
        let file = folder.appendingPathComponent("a.xmp"), text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("<rdf:li>A &lt;B&gt;</rdf:li>") && text.contains("© 2026 A &amp; B</rdf:li>"))
        #expect(text.contains("Pears of Winter still life</rdf:li>") && text.contains("<rdf:li>wood</rdf:li>"))
        let parser = XMLParser(data: Data(text.utf8))
        #expect(parser.parse())
        // Never over a file that is there, and never for a JPEG.
        try Data("mine".utf8).write(to: file)
        #expect(try notes.write(beside: folder.appendingPathComponent("a.CR3"), in: shoot()) == nil)
        #expect(try notes.write(beside: folder.appendingPathComponent("b.JPG"), in: shoot()) == nil)
        #expect(try String(contentsOf: file, encoding: .utf8) == "mine")
    }

    @Test func theCopyrightIsMadeFromNameAndYear() {
        func line(_ copyright: String = "", name: String = "A Name", day: String = "2026-12-24") -> String {
            PhotoNotes(creator: name, copyright: copyright).filled(for: Shoot(name: "Pears", day: day, root: root)).copyright
        }
        #expect(line() == "© 2026 A Name" && line(day: "2027-01-01") == "© 2027 A Name" && line(name: "  A Name ") == "© 2026 A Name")
        #expect(line(name: " ") == "" && line("  ") == "© 2026 A Name")
        #expect(line("All mine, {year}") == "All mine, 2026" && line("© 2020 A Studio", day: "2027-01-01") == "© 2020 A Studio")
    }

    @Test func theCreditStaysAndTheRestDoesNot() {
        let notes = PhotoNotes(creator: "A Name ", copyright: "All mine", caption: "Pears", keywords: "fruit")
        #expect(notes.credit == PhotoNotes(creator: "A Name", copyright: "All mine"))
        #expect(PhotoNotes(caption: "Pears").credit == nil && PhotoNotes().credited(to: nil) == nil)
        // The usual line, typed by hand, goes on with the next year. Any other one stays.
        for usual in ["", "© 2025 A Name", "© {year} A Name"] {
            #expect(PhotoNotes(creator: "A Name", copyright: usual).credit?.copyright == "")
        }
        for own in ["© 2025 A Studio", "© A Name", "©", "© 2025 A Name, all rights reserved"] {
            #expect(PhotoNotes(creator: "A Name", copyright: own).credit?.copyright == own)
        }
        #expect(notes.credited(to: PhotoNotes(creator: "Another")) == PhotoNotes(creator: "Another", caption: "Pears", keywords: "fruit"))
        #expect(notes.credited(to: nil) == PhotoNotes(caption: "Pears", keywords: "fruit"))
    }

    @Test func stacksGetTheirOwnFolders() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var photos = PhotoNames()
        var folders = SeriesFolders(kind: "Stack", size: 2, in: shoot().setFolder)
        for name in ["IMG_0001.JPG", "IMG_0001.CR3", "IMG_0002.JPG", "IMG_0003.JPG"] {
            try write(photos.place(for: name, in: shoot(separatesRaw: name.contains("0001")), source: "", group: folders.folder(for: name)))
        }
        folders.limit = 3
        #expect(folders.folder(for: "IMG_0004.JPG") == nil && folders.folder(for: "IMG_0002.CR3") == "Stack 01")
        let files = try FileManager.default.subpathsOfDirectory(atPath: shoot().setFolder.path).filter { $0.contains(".") }.sorted()
        #expect(files == ["Stack 01/2026.12.24_Winter still life_0002.JPG", "Stack 01/JPEG/2026.12.24_Winter still life_0001.JPG",
                          "Stack 01/RAW/2026.12.24_Winter still life_0001.CR3", "Stack 02/2026.12.24_Winter still life_0003.JPG"])
        // The next series goes on counting.
        var next = SeriesFolders(kind: "Stack", size: 2, in: shoot().setFolder)
        #expect(next.folder(for: "9.JPG") == "Stack 03")
        #expect(SeriesFolders.isSeries("Bracket 12") && !SeriesFolders.isSeries("Stacks") && !SeriesFolders.isSeries("Stack of books"))
    }

    @Test func olderShootsKeepTheirFolder() throws {
        // As saved before the date was written with dots.
        var saved = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(shoot())) as? [String: Any])
        #expect(saved["nameParts"] as? [String] == ["Shoot", "Set"], "Earlier versions need it")
        saved["dateStyle"] = nil
        saved["nameParts"] = ["Date", "Camera"]
        let older = try JSONDecoder().decode(Shoot.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(older.folder.path == root.path + "/2026/2026-12-24 Winter still life")
        #expect(shoot().folder.path == root.path + "/2026.12.24 Winter still life")
    }

    @Test func findsWhatTheSecondPlaceLacks() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let second = base.appendingPathComponent("Second", isDirectory: true)
        let shoot = Shoot(name: "Winter", set: "Pears", day: "2026-12-24", root: base.appendingPathComponent("First", isDirectory: true))
        func write(_ name: String, _ size: Int, to folder: URL) throws -> URL {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent(name)
            try Data(count: size).write(to: file)
            return file
        }
        let names = [("a.CR3", 5), ("a.xmp", 2), ("b.JPG", 3), ("c.JPG", 4), ("notes.txt", 1)]
        let files = try names.map { try write($0.0, $0.1, to: shoot.setFolder) }
        let there = try #require(SecondPlace.folder(of: files[0], below: shoot.root, in: second))
        #expect(there.path == second.path + "/2026.12.24 Winter/Pears")
        #expect(SecondPlace.missing(from: shoot, in: second).map(\.lastPathComponent) == ["a.CR3", "a.xmp", "b.JPG", "c.JPG"])
        // One whole copy, one cut short, and a sidecar that was changed since.
        _ = try write("a.CR3", 5, to: there)
        _ = try write("b.JPG", 1, to: there)
        _ = try write("a.xmp", 9, to: there)
        #expect(SecondPlace.missing(from: shoot, in: second).map(\.lastPathComponent) == ["b.JPG", "c.JPG"])
        #expect(SecondPlace.folder(of: base.appendingPathComponent("x.JPG"), below: shoot.root, in: second) == nil)
    }

    @Test func namesAreSafe() {
        #expect(shoot("../a/b: c").title == "-a-b- c")
        #expect(shoot("  ").title == "Untitled shoot")
        #expect(shoot("..").title == "Untitled shoot")
        #expect(shoot("a\nb").folderTitle == "2026.12.24 a-b")
        #expect(shoot(set: "/").setFolder.deletingLastPathComponent().path == shoot().folder.path)
        let long = shoot(String(repeating: "雪", count: 200), set: String(repeating: "é", count: 200))
        #expect(long.folderTitle.utf8.count < 255 && PhotoNames().preview(in: long, day: "", folder: root, source: "", newest: "IMG_0155.JPG", details: NameDetails()).utf8.count < 240)
    }

    @Test func lightroomNotesWaitOnDisk() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = LightroomInbox(folder: root)
        #expect(inbox.waiting == 0 && !inbox.isPluginRunning())
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try inbox.add(photo: URL(fileURLWithPath: "/p/b.CR3"), to: shoot(), date: start.addingTimeInterval(0.01))
        try inbox.add(photo: URL(fileURLWithPath: "/p/a.JPG"), to: shoot(), date: start)
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        #expect(try String(contentsOf: root.appendingPathComponent(names[0]), encoding: .utf8)
            == "photo=/p/a.JPG\nshoot=2026.12.24 Winter still life\nset=Pears\n")

        let failed = root.appendingPathComponent("failed")
        try FileManager.default.createDirectory(at: failed, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: root.appendingPathComponent(names[0]), to: failed.appendingPathComponent(names[0]))
        #expect(inbox.waiting == 1 && inbox.failed == 1)
        try inbox.retryFailed()
        #expect(inbox.waiting == 2 && inbox.failed == 0)

        let life = root.appendingPathComponent("plugin.txt")
        try "123".write(to: life, atomically: true, encoding: .utf8)
        #expect(inbox.isPluginRunning() && !inbox.isPluginRunning(at: Date().addingTimeInterval(60)))
        try "stopped".write(to: life, atomically: true, encoding: .utf8)
        #expect(!inbox.isPluginRunning())
    }
}

struct MarkTests {
    @Test func buttonsStepAndToggle() {
        var marks = PhotoMarks()
        let flag = MarkButton(.stepFlag)
        let flags: [PhotoMarks.Flag?] = (0..<3).map { _ in marks = flag.press(on: marks).marks; return marks.flag }
        #expect(flags == [.pick, .reject, nil])
        let stars = MarkButton(.stepStars)
        let counts: [Int] = (0..<6).map { _ in marks = stars.press(on: marks).marks; return marks.stars }
        #expect(counts == [1, 2, 3, 4, 5, 0])
        let color = MarkButton(.stepColor)
        let colors: [PhotoMarks.Color?] = (0..<6).map { _ in marks = color.press(on: marks).marks; return marks.color }
        #expect(colors == [.red, .yellow, .green, .blue, .purple, nil])

        // A mix is given and taken away as one, and leaves the rest alone.
        let yes = MarkButton(.flag(.pick), .stars(5), .next)
        let blue = PhotoMarks(stars: 2, color: .blue)
        let (given, then) = yes.press(on: blue)
        #expect(!yes.isOn(blue) && given == PhotoMarks(flag: .pick, stars: 5, color: .blue) && then == [.next])
        let (taken, after) = yes.press(on: given)
        #expect(taken == PhotoMarks(color: .blue) && after.isEmpty)
        #expect(MarkButton(.clear).press(on: blue).marks.isEmpty && MarkButton(.next).press(on: blue) == (blue, [.next]))
        #expect(MarkButton(.flag(nil), .stars(0)).press(on: given).marks == PhotoMarks(color: .blue))
        #expect(MarkButton(.keepOnly, .nextGroup).press(on: blue) == (blue, [.keepOnly, .nextGroup]))
        #expect(!MarkButton().isOn(PhotoMarks()) && MarkButton(.color(.red), tint: .green).shade(for: PhotoMarks()) == .green)
    }

    @Test func buttonNames() throws {
        #expect(MarkButton(.flag(.reject), .stars(1), .color(.red), .next).title() == "Reject, 1 star, red")
        #expect(MarkButton(.color(.green)).title() == "Green" && MarkButton(.flag(.pick), label: "Yes").title() == "Yes")
        #expect(MarkButton(.stepStars).title(for: PhotoMarks(stars: 2)) == "2 stars" && MarkButton(.next).title() == "Next photo")
        #expect(MarkButton(.flag(.pick), .lightroom).title() == "Pick, send to Lightroom" && MarkButton().title() == "Does nothing")
        for action in MarkAction.choices.flatMap(\.actions) { #expect(MarkAction(word: action.word) == action && !action.symbol.isEmpty) }
        #expect(MarkAction(word: "stars:9") == nil && MarkAction(word: "color:pink") == nil && MarkAction(word: "dance") == nil)
    }

    @Test func setsKeepTheirButtons() throws {
        for set in MarkSet.library {
            #expect(set.buttons.count == set.layout.count && !set.buttons.indices.contains(where: set.repeatsKey))
            #expect(try JSONDecoder().decode(MarkSet.self, from: JSONEncoder().encode(set)) == set)
        }
        var set = MarkSet.standard[0]
        set.buttons[2].key = "1"
        #expect(set.repeatsKey(of: 0) && set.repeatsKey(of: 2) && !set.repeatsKey(of: 1))
        // A smaller layout and back again.
        set = MarkSet.standard[0]
        let before = set.buttons
        set.layout = .halves
        #expect(set.buttons == Array(before.prefix(2)))
        set.buttons[0].label = "First"
        set.layout = .quarters
        #expect(set.buttons.count == 4 && set.buttons[0].label == "First" && set.buttons[3] == before[3])
        set.swap(0, 3)
        #expect(set.buttons[3].label == "First" && set.buttons.map(\.key) == ["1", "2", "3", "4"])
        set.layout = .sixths
        #expect(set.buttons.map(\.key) == ["1", "2", "3", "4", "5", "6"])
    }

    @Test func namesEachStep() {
        let old = MarkSet.standard[0]
        func step(_ body: (inout MarkSet) -> Void) -> String {
            var new = old
            body(&new)
            let (name, goesOn) = new.change(from: old)
            return name + (goesOn ? "…" : "")
        }
        #expect(step { $0.name = "Mine" } == "Rename Button…" && step { $0.splitX = 0.4 } == "Resize Zones…" && step { $0.look.outline = 1 } == "Change Outline…")
        #expect(step { $0.layout = .sixths } == "Change Layout" && step { $0.look.size = .large } == "Change Look" && step { $0.swap(0, 3) } == "Swap Zones")
        #expect(step { $0.buttons[1].label = "Yes" } == "Rename Zone…" && step { $0.buttons[1].tint = .red } == "Change Color" && step { $0.buttons[1].key = "7" } == "Change Key")
        #expect(step { $0.buttons[1].hold = [.clear] } == "Add Action" && step { $0.buttons[0].hold = [] } == "Remove Action" && step { $0.buttons[1].actions = [.zoom] } == "Change Actions")
    }

    /// The form in which the first version saved its sets.
    @Test func readsOlderSets() throws {
        let saved = """
        {"name":"Mine","symbol":"star","key":"R","buttons":[
        {"kind":"Give marks","flag":"pick","stars":5,"color":"green","label":"Yes","key":"1","movesOn":true},
        {"kind":"Step through stars","label":"","key":"2","movesOn":false,"tint":"red"},
        {"kind":"Clear marks","label":"","key":"3","movesOn":true},{"kind":"Next photo","label":"","key":"4","movesOn":false}]}
        """
        let set = try JSONDecoder().decode(MarkSet.self, from: Data(saved.utf8))
        #expect(set.buttons.map(\.actions) == [[.flag(.pick), .stars(5), .color(.green), .next], [.stepStars], [.clear, .next], [.next]])
        #expect(set.buttons[0].label == "Yes" && set.buttons[1].tint == .red && set.layout == .quarters && set.look == MarkLook())
        let newer = #"{"name":"N","symbol":"star","key":"R","layout":"Spiral","splitX":9,"splitY":-3,"buttons":[{"actions":["flag:pick","fly"],"key":"1","tint":"pink"}]}"#
        let read = try JSONDecoder().decode(MarkSet.self, from: Data(newer.utf8))
        #expect(read.buttons[0].actions == [.flag(.pick)] && read.buttons[0].tint == nil && read.layout == .quarters && read.splitX == 0.8 && read.splitY == 0.2)
    }

    @Test func zonesCoverThePhoto() {
        for layout in ZoneLayout.allCases {
            for (x, y) in [(0.5, 0.5), (0.2, 0.8), (0.8, 0.2), (0, 1)] {
                let zones = layout.zones(x: x, y: y)
                #expect(zones.count == layout.count)
                let area = zones.map { $0.width * $0.height }.reduce(0, +)
                #expect(abs(area - (layout == .strip ? 1 - min(max(y, 0.5), 0.8) : 1)) < 0.0001)
                #expect(zones.allSatisfy { $0.width >= 0.19 && $0.height >= 0.19 && $0.x >= 0 && $0.x + $0.width <= 1.0001 && $0.y + $0.height <= 1.0001 })
            }
        }
        #expect(ZoneLayout.quarters.zones().map(\.isTop) == [true, true, false, false])
        #expect(ZoneLayout.sixths.zones().map(\.side) == [.left, .middle, .right, .left, .middle, .right])
        #expect(ZoneLayout.halves.zones().map(\.isTop) == [false, false])
    }

    @Test func marksSurviveACrash() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("marks.json"), journal = root.appendingPathComponent("marks.journal")
        var store = MarkStore(file: file)
        try store.set(["/a": PhotoMarks(flag: .pick), "/b": PhotoMarks(stars: 3)])
        try store.set(["/a": PhotoMarks(), "/c\n\"é": PhotoMarks(color: .red)])
        // Nothing was tidied, and the last line was cut short.
        let handle = try FileHandle(forWritingTo: journal)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"photo":"/d","ma"#.utf8))
        try handle.close()
        store = MarkStore(file: file)
        #expect(store.all == ["/b": PhotoMarks(stars: 3), "/c\n\"é": PhotoMarks(color: .red)])
        #expect(!FileManager.default.fileExists(atPath: journal.path))
        #expect(MarkStore(file: file).all == store.all)
        try store.set(["/e": PhotoMarks(stars: 1)])
        #expect(MarkStore(file: file)["/e"].stars == 1 && MarkStore(file: file)["/none"].isEmpty)
    }

    @Test func losesNothingItCannotRead() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("marks.json")
        func aside() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.contains("not read") } }
        var store = MarkStore(file: file)
        try store.set(["/a": PhotoMarks(stars: 4)])
        try store.tidy()
        // One entry as a later version might write it.
        let good = try String(contentsOf: file, encoding: .utf8)
        let later = good.dropLast() + #","/b":"new"}"#
        try later.write(to: file, atomically: true, encoding: .utf8)
        store = MarkStore(file: file)
        #expect(store.all == ["/a": PhotoMarks(stars: 4)])
        let kept = try aside()
        #expect(kept.count == 1)
        #expect(try String(contentsOf: root.appendingPathComponent(kept[0]), encoding: .utf8) == String(later))
        // A file that is damaged as a whole.
        try FileManager.default.removeItem(at: root.appendingPathComponent(kept[0]))
        try "{".write(to: file, atomically: true, encoding: .utf8)
        #expect(MarkStore(file: file).all.isEmpty)
        #expect(try aside().count == 1)
    }

    // MARK: Drawings

    @Test func keepsDrawings() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("drawings.json")
        var store = PhotoStore<Sketch>(file: file)
        let sketch = Sketch([.init(.pen, .red, width: 0.004, points: [.init(x: 0.1, y: 0.2), .init(x: 1 / 3, y: 1.7)]), .init(.circle, .blue, width: 0.01)])
        #expect(sketch.lines[0].points[1] == .init(x: 0.33333, y: 1), "Nothing lies outside the photo")
        try store.set(["/a": sketch, "/b": sketch])
        try store.set(["/b": Sketch()])
        #expect(PhotoStore<Sketch>(file: file).all == ["/a": sketch])
        try store.tidy()
        #expect(PhotoStore<Sketch>(file: file)["/a"] == sketch && PhotoStore<Sketch>(file: file)["/b"].isEmpty)
    }

    @Test func drawsLines() {
        func line(_ tool: Sketch.Tool, _ places: (Double, Double)...) -> Sketch.Line { .init(tool, .red, width: 0.005, points: places.map { .init(x: $0.0, y: $0.1) }) }
        #expect(line(.pen, (0.1, 0.1), (0.2, 0.1), (0.2, 0.3)).steps(width: 1000, height: 500)
            == [.move(x: 100, y: 50), .curve(x: 200, y: 100, bendX: 200, bendY: 50), .line(x: 200, y: 150)])
        #expect(line(.circle, (0.5, 0.6), (0.2, 0.2)).steps(width: 1000, height: 500) == [.oval(x: 200, y: 100, width: 300, height: 200)])
        // The head points where the arrow goes, with one wing on each side.
        let arrow = line(.arrow, (0.1, 0.5), (0.6, 0.5)).steps(width: 1000, height: 500)
        guard arrow.count == 5, case .move(let leftX, let leftY) = arrow[2], case .line(let rightX, let rightY) = arrow[4] else { Issue.record("No arrow"); return }
        #expect(arrow[1] == .line(x: 600, y: 250) && arrow[3] == arrow[1])
        #expect(abs(leftX - rightX) < 0.001 && leftX < 600 && abs(leftY + rightY - 500) < 0.001 && leftY != rightY)
        #expect(abs(hypot(leftX - 600, leftY - 250) - 30) < 0.001)

        #expect(line(.pen, (0.1, 0.1)).steps(width: 1000, height: 500).isEmpty && line(.arrow, (0.1, 0.1), (0.1, 0.1)).steps(width: 1000, height: 500).isEmpty)
        #expect(!line(.pen, (0.1, 0.1), (0.105, 0.1)).isLarge(width: 1000, height: 500) && line(.pen, (0.1, 0.1), (0.1, 0.2)).isLarge(width: 1000, height: 500))
    }

    @Test func findsPhotosOfAShoot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let shoot = Shoot(name: "A", day: "2026-12-24", root: root)
        for (index, path) in ["Pears/RAW/A_0001.CR3", "Pears/JPEG/A_0001.JPG", "A_0002.JPG", "notes.txt", ".A_0003.JPG"].enumerated() {
            let file = shoot.folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index))], ofItemAtPath: file.path)
        }
        #expect(ShootFiles.photos(in: shoot).map { $0.map(\.lastPathComponent) } == [["A_0002.JPG"], ["A_0001.JPG", "A_0001.CR3"]])
    }

    @Test func onlyTheNewestMarksWait() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = LightroomInbox(folder: root)
        let photo = URL(fileURLWithPath: "/p/a.CR3"), start = Date(timeIntervalSince1970: 1_800_000_000)
        try inbox.add(photo: photo, to: Shoot(name: "A", root: root), date: start)
        try inbox.mark(photo: photo, with: PhotoMarks(stars: 3), date: start.addingTimeInterval(1))
        try inbox.mark(photo: URL(fileURLWithPath: "/p/b.CR3"), with: PhotoMarks(), date: start.addingTimeInterval(2))
        try inbox.mark(photo: photo, with: PhotoMarks(flag: .reject, stars: 4, color: .red), date: start.addingTimeInterval(3))
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        #expect(names.count == 3)
        #expect(try String(contentsOf: root.appendingPathComponent(names[1]), encoding: .utf8) == "photo=/p/b.CR3\npick=0\nrating=0\ncolor=none\n")
        #expect(try String(contentsOf: root.appendingPathComponent(names[2]), encoding: .utf8) == "photo=/p/a.CR3\npick=-1\nrating=4\ncolor=red\n")
    }
}

@Suite struct LightroomLookTests {
    @Test func writesOneNoteForEachPhoto() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let inbox = LightroomInbox(folder: folder), photo = URL(fileURLWithPath: "/p/a.CR3"), start = Date(timeIntervalSince1970: 1_800_000_000)
        try inbox.mark(photo: photo, with: PhotoMarks(stars: 3), date: start)
        try inbox.adjust([photo: LightroomLook(exposure: 1, balance: .asShot, crop: nil)], date: start.addingTimeInterval(1))
        try inbox.adjust([photo: LightroomLook(exposure: -0.67, balance: .kelvin(5600, 4), crop: .init(left: 0.1, top: 0, right: 0.6, bottom: 1))], date: start.addingTimeInterval(2))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(names.count == 2, "the newest look, and the marks stay")
        #expect(try String(contentsOf: folder.appendingPathComponent(names[1]), encoding: .utf8)
            == "photo=/p/a.CR3\nlook=yes\nexposure=-0.67\nkelvin=5600\ntint=4\nleft=0.1\ntop=0\nright=0.6\nbottom=1\n")
    }

    /// The upper left corner of an upright photo is another one on the sensor.
    @Test(arguments: [(1, 0.0, 0.0), (3, 0.75, 0.5), (6, 0.0, 0.75), (8, 0.5, 0.0)]) func turnsACropToTheSensor(_ orientation: Int, _ left: Double, _ top: Double) {
        let crop = LightroomLook.Crop(left: 0, top: 0, right: 0.25, bottom: 0.5).onSensor(orientation)
        #expect(crop.left == left && crop.top == top)
        #expect(abs((crop.right - crop.left) * (crop.bottom - crop.top) - 0.125) < 1e-9)
    }
}

@Suite struct ReadinessTests {
    @Test func passesCaptionsOn() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let inbox = LightroomInbox(folder: folder), photo = URL(fileURLWithPath: "/p/a.CR3")
        try inbox.describe(photo, caption: "", keywords: [" "])
        #expect(inbox.waiting == 0)
        try inbox.describe(photo, caption: "A pear\non a table.", keywords: ["pear", "still life, fruit"])
        let job = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        #expect(try String(contentsOf: job, encoding: .utf8) == "photo=/p/a.CR3\nwords=yes\ncaption=A pear on a table.\nkeywords=pear,still life  fruit\n")
    }

    @Test func countsPhotosThatStillFit() {
        #expect(DriveRoom(name: "A", free: 900_000_000, photoSize: 50_000_000).photos == 0)
        #expect(DriveRoom(name: "A", free: 900_000_000, photoSize: 50_000_000).level == .almostFull)
        #expect(DriveRoom(name: "A", free: 3_500_000_000, photoSize: 50_000_000).photos == 50)
        #expect(DriveRoom(name: "A", free: 3_500_000_000, photoSize: 50_000_000).level == .low)
        #expect(DriveRoom(name: "A", free: 500_000_000_000, photoSize: 50_000_000).level == .plenty)
        // Small JPEGs would fit by the hundred, but the Mac itself runs short.
        #expect(DriveRoom(name: "A", free: 4_000_000_000, photoSize: 2_000_000).level == .low)
    }

    @Test func passesThePresetOn() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let inbox = LightroomInbox(folder: folder)
        #expect(inbox.presets.isEmpty)
        inbox.askForPresets()
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("presets.wanted").path))
        try Data("u-1\tStudio\tSoft\nbroken\nu-2\t\tPunch\n".utf8).write(to: folder.appendingPathComponent("presets.txt"))
        #expect(inbox.presets == [LightroomPreset(id: "u-1", folder: "Studio", name: "Soft"), LightroomPreset(id: "u-2", folder: "", name: "Punch")])
        var shoot = Shoot(name: "Pears", root: folder, sendsToLightroom: true)
        shoot.preset = inbox.presets[0]
        try inbox.add(photo: folder.appendingPathComponent("a.CR3"), to: shoot)
        let job = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first { $0.pathExtension == "job" })
        #expect(try String(contentsOf: job, encoding: .utf8).contains("\npreset=u-1\n"))
        // A shoot from before there were presets can still be read.
        #expect(try JSONDecoder().decode(Shoot.self, from: JSONEncoder().encode(shoot)) == shoot)
    }
}
