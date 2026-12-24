import AppKit
import Cameras
import Foundation
import Shoots
import Testing
@testable import Clickstop

/// Where new shoots go.
@MainActor @Suite struct ShootBookTests {
    @Test func aChosenFolderIsForNewShoots() {
        // Nothing here waits, so no other test sees what is saved in between.
        let before = Storage.defaults.data(forKey: "shoots")
        defer { Storage.defaults.set(before, forKey: "shoots") }
        Storage.defaults.removeObject(forKey: "shoots")
        let first = URL(fileURLWithPath: "/tmp/first", isDirectory: true), second = URL(fileURLWithPath: "/tmp/second", isDirectory: true)

        let book = ShootBook()
        let pears = Shoot(name: "Pears", root: first)
        book.start(pears)
        #expect(book.root == first)

        book.keepShoots(in: second)
        #expect(book.root == second && book.draft(sendsToLightroom: false).root == second)
        #expect(book.folder.path.hasPrefix("/tmp/first/"), "The current shoot goes on where it is")
        book.start(set: "Bowl")
        #expect(book.current?.root == first && book.root == second)

        book.start(Shoot(name: "Apples", root: second))
        book.start(pears)
        #expect(book.current?.root == first && book.root == second, "Going on with an older shoot does not move the next one")
        #expect(ShootBook().root == second, "The choice is there after a restart")
    }

    @Test func thePhotographerIsTypedOnce() {
        let before = Storage.defaults.data(forKey: "shoots")
        defer { Storage.defaults.set(before, forKey: "shoots") }
        Storage.defaults.removeObject(forKey: "shoots")
        let root = Storage.photos, me = PhotoNotes(creator: "A Name")
        func offered(_ book: ShootBook) -> PhotoNotes? { book.draft(sendsToLightroom: false).notes }

        let book = ShootBook()
        #expect(offered(book) == nil)
        book.start(Shoot(name: "Plain", root: root))
        book.describe(PhotoNotes(creator: "A Name", copyright: "© 2020 A Name", caption: "Pears"))
        #expect(book.current?.notes?.caption == "Pears" && offered(book) == me)

        // Shoots without a name of their own get it, also after a restart. One with its own keeps it.
        book.start(Shoot(name: "Apples", root: root))
        #expect(book.current?.notes == me && ShootBook().current?.notes == me && offered(ShootBook()) == me)
        var other = Shoot(name: "Guest", root: root)
        other.notes = PhotoNotes(creator: "A Guest", copyright: "Theirs")
        book.start(other)
        #expect(book.current?.notes == other.notes && offered(book) == me)

        // Taken out means taken out.
        book.describe(nil)
        #expect(book.current?.notes == nil && offered(book) == nil && offered(ShootBook()) == nil)
    }

    /// A name that was typed before the app kept it.
    @Test func thePhotographerOfEarlierShootsIsFound() throws {
        let before = Storage.defaults.data(forKey: "shoots")
        defer { Storage.defaults.set(before, forKey: "shoots") }
        Storage.defaults.removeObject(forKey: "shoots")
        let book = ShootBook()
        var pears = Shoot(name: "Pears", root: Storage.photos)
        pears.notes = PhotoNotes(creator: "A Name", copyright: "© {year} A Name", caption: "Pears")
        book.start(pears)
        book.start(Shoot(name: "Apples", root: Storage.photos))
        let data = try #require(Storage.defaults.data(forKey: "shoots"))
        var saved = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        saved["credit"] = nil
        Storage.defaults.set(try JSONSerialization.data(withJSONObject: saved), forKey: "shoots")
        #expect(ShootBook().credit == PhotoNotes(creator: "A Name") && ShootBook().current?.notes == PhotoNotes(creator: "A Name"))
    }

    @Test func importSharesThePhotographer() {
        let before = Storage.defaults.data(forKey: "shoots")
        defer { Storage.defaults.set(before, forKey: "shoots") }
        Storage.defaults.removeObject(forKey: "shoots")
        let book = ShootBook(), importer = ImportModel(shoots: book, lightroom: LightroomLink())
        importer.options.separatesRaw.toggle()
        importer.describe(PhotoNotes(creator: "A Name", caption: "Pears"))
        #expect(book.credit == PhotoNotes(creator: "A Name") && importer.options.notes?.caption == "Pears")
        // A name that is changed elsewhere is there the next time, and the caption stays.
        book.keepCredit(of: PhotoNotes(creator: "Another"))
        importer.isOpen = true
        defer { importer.isOpen = false }
        #expect(importer.options.notes == PhotoNotes(creator: "Another", caption: "Pears"))
    }

    /// A test that opens the marks of the app in use could lose one.
    @Test func testsKeepAwayFromRealFiles() {
        let temporary = FileManager.default.temporaryDirectory.path
        #expect([Storage.folder, Storage.caches, Storage.photos].allSatisfy { $0.path.hasPrefix(temporary) })
    }

    /// Marks, drawings and the list of copied photos lie in the folder that had the app's older name.
    @Test func folderFollowsTheNewName() throws {
        let files = FileManager.default, root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: root) }
        let older = root.appendingPathComponent("Detent", isDirectory: true), folder = root.appendingPathComponent("Clickstop", isDirectory: true)
        let marks = Data("marks".utf8)
        // Nothing to carry over.
        #expect(Storage.renamed(folder, from: older, isInUse: false) == folder)
        #expect(!files.fileExists(atPath: older.path))

        try files.createDirectory(at: older.appendingPathComponent("Lightroom"), withIntermediateDirectories: true)
        try marks.write(to: older.appendingPathComponent("marks.json"))
        // An older copy of the app is open.
        #expect(Storage.renamed(folder, from: older, isInUse: true) == older)
        #expect(!files.fileExists(atPath: folder.path))

        #expect(Storage.renamed(folder, from: older, isInUse: false) == folder)
        #expect(try Data(contentsOf: folder.appendingPathComponent("marks.json")) == marks)
        // What an older copy writes later arrives in the same folder.
        try Data("job".utf8).write(to: older.appendingPathComponent("Lightroom/1.job"), options: .atomic)
        #expect(try files.contentsOfDirectory(atPath: folder.path).sorted() == ["Lightroom", "marks.json"])
        #expect(files.fileExists(atPath: folder.appendingPathComponent("Lightroom/1.job").path))
        // The next start leaves it all alone.
        #expect(Storage.renamed(folder, from: older, isInUse: false) == folder)
        #expect(try Data(contentsOf: folder.appendingPathComponent("marks.json")) == marks)
    }

    /// Lightroom has one plug-in of the app at any time, also when something goes wrong in between.
    @Test func newPluginTakesThePlaceOfTheOlder() throws {
        let files = FileManager.default, root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: root) }
        let modules = root.appendingPathComponent("Modules", isDirectory: true), source = root.appendingPathComponent("Clickstop.lrplugin", isDirectory: true)
        for plugin in [source, modules.appendingPathComponent("Other.lrplugin")] {
            try files.createDirectory(at: plugin, withIntermediateDirectories: true)
            try Data(plugin.path.utf8).write(to: plugin.appendingPathComponent("Info.lua"))
        }
        // Lightroom was never set up.
        LightroomLink.replaceOlderPlugins(in: modules, with: source)
        #expect(try files.contentsOfDirectory(atPath: modules.path) == ["Other.lrplugin"])

        try files.copyItem(at: source, to: modules.appendingPathComponent("Detent.lrplugin"))
        // The new one cannot be added, so the older one stays.
        LightroomLink.replaceOlderPlugins(in: modules, with: root.appendingPathComponent("Missing.lrplugin"))
        #expect(try files.contentsOfDirectory(atPath: modules.path).sorted() == ["Detent.lrplugin", "Other.lrplugin"])

        LightroomLink.replaceOlderPlugins(in: modules, with: source)
        #expect(try files.contentsOfDirectory(atPath: modules.path).sorted() == ["Clickstop.lrplugin", "Other.lrplugin"])
        #expect(files.contentsEqual(atPath: source.path, andPath: modules.appendingPathComponent("Clickstop.lrplugin").path))
    }

    @Test func rowsHaveOneCapitalLetter() {
        #expect([CameraSetting.whiteBalance, .iso, .pictureStyle, .noiseReduction].map(\.rowTitle) == ["White balance", "ISO", "Picture style", "High ISO noise reduction"])
    }
}

/// How the controls share a row below the picture.
@Suite struct ControlRowTests {
    @Test func showsAllButtonsWhereThereIsRoom() {
        #expect(ControlRow(width: 1488, dials: 3, tiles: 6).shown == 6)
        #expect(ControlRow(width: 1076, dials: 3, tiles: 6).shown == 6)
        #expect(ControlRow(width: 1488, dials: 5, tiles: 9).shown == 9)
        #expect(ControlRow(width: 1076, dials: 4, tiles: 6).shown == 6, "The standard set in the smallest window")
    }

    @Test func aLowColumnKeepsItsDials() {
        #expect(ControlColumn(height: 860, dials: 3, tiles: 6, hasWide: true).shown == 6)
        #expect(ControlColumn(height: 640, dials: 3, tiles: 6, hasWide: true).shown == 6)
        #expect(ControlColumn(height: 640, dials: 5, tiles: 9, hasWide: true).shown == 2)
    }

    @Test(arguments: [1076.0, 1100, 1280, 1488, 1728], 0...5)
    func neverSqueezesADial(width: Double, dials: Int) {
        for tiles in 1...CameraSetting.forTiles.count {
            let row = ControlRow(width: width, dials: dials, tiles: tiles)
            #expect(row.shown == tiles || row.shown == row.columns * 2 - 1)
            #expect(width - row.shutter - row.tiles - Double(dials + 1) * Theme.gap >= Double(dials) * 112)
        }
    }
}

@Suite struct NightModeTests {
    @Test func staysReadable() {
        var look = NightMode.Look()
        (look.brightness, look.redness) = (0, 1)
        #expect(look.levels == (NightMode.Look.darkest, 0, 0))
        (look.brightness, look.redness) = (1, 0)
        #expect(look.levels == (1, 1, 1))
    }
}

/// What the app says when no camera is connected.
@MainActor @Suite struct ConnectionTests {
    @Test func tellsApartWhyThereIsNoCamera() {
        #expect(CameraSearch(camera: nil, seconds: 60, apps: []).steps.count == 5)
        #expect(CameraSearch(camera: "Canon EOS R5", seconds: 3, apps: []) == .opening("Canon EOS R5"))
        let blocked = CameraSearch(camera: "Canon EOS R5", seconds: 30, apps: ["EOS Utility 3"])
        #expect(blocked.steps.first?.title == "Quit EOS Utility 3")
        #expect(CameraSearch.holds(camera: "EOS Utility 3") && !CameraSearch.holds(camera: "Finder"))
    }

    @Test func knowsAHub() {
        #expect(!USBLink.isBehindHub(location: 0x0210_0000))
        #expect(USBLink.isBehindHub(location: 0x0211_0000) && USBLink.isBehindHub(location: 0x0014_2300))
    }

    @Test func logComesBackAndSaysNothingTwice() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).log")
        defer { try? FileManager.default.removeItem(at: file) }
        let log = ActivityLog(file: file)
        log.add(.event, "Connected")
        log.add(.problem, "The camera is busy.\nTry again.")
        log.add(.problem, "The camera is busy.\nTry again.")
        log.add(.photo, "a\tb")
        let again = ActivityLog(file: file)
        #expect(again.entries.map(\.text) == ["Connected", "The camera is busy. Try again.", "a\tb"])
        #expect(again.entries.map(\.kind) == [.event, .problem, .photo])
    }
}

@MainActor @Suite struct NameFieldTests {
    @Test func everyChangeCanBeUndone() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 100), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let field = PatternTextView()
        window.contentView?.addSubview(field)
        guard let undo = window.undoManager else { return #expect(Bool(false), "The window has no Undo") }
        undo.groupsByEvent = false
        var steps = [field.pattern]
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
            steps.append(field.pattern)
        }
        func type(_ text: String) { field.insertText(text, replacementRange: field.selectedRange()) }
        step { type("{shoot}") }
        step { type("one/two") }
        step { field.add(.iso) }
        step { type("x") }
        step { field.add(.number) }
        #expect(steps == ["", "{shoot}", "{shoot}onetwo", "{shoot}onetwo{iso}", "{shoot}onetwo{iso}x", "{shoot}onetwo{iso}x{number}"])
        for before in steps.dropLast().reversed() {
            undo.undo()
            #expect(field.pattern == before)
        }
        for after in steps.dropFirst() {
            undo.redo()
            #expect(field.pattern == after)
        }
        #expect(!undo.canRedo)
    }

    @Test func theNumberStaysInTheTitleBar() {
        let name = "2026.12.24_Portraits Lena_0001"
        #expect(ShootingView.subtitle(set: "", next: name, room: 40) == "Next: " + name)
        for room in 24...60 {
            let title = ShootingView.subtitle(set: "Window light", next: name, room: room)
            #expect(title.hasSuffix("_0001") && title.count <= room)
        }
        #expect(ShootingView.subtitle(set: "Window light", next: name, room: 60) == "Window light  Next: " + name)
    }
}
