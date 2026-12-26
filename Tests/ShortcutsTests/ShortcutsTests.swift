import Foundation
import Testing
@testable import Shortcuts

struct ShortcutsTests {
    private func command(_ code: String, _ place: KeyPlace, _ keys: KeyMap = KeyMap()) -> KeyCommand? {
        let strokes = Shortcut(code: code)!.strokes
        return strokes.count == 2 ? keys.command(after: strokes[0], for: [strokes[1]], in: place) : keys.command(for: strokes, in: place)
    }

    // MARK: Keys

    @Test func readsAndWritesShortcuts() throws {
        for code in ["A", "⇧⌘I", "Space", "⌥1", "R L", "⌘Down", "\\", "F5", "⌃⌥⇧⌘F12"] { #expect(Shortcut(code: code)?.code == code) }
        for code in ["", " ", "Enter", "F20", "A B C"] { #expect(Shortcut(code: code) == nil, "\(code)") }
        let both = try #require(Shortcut(code: "⇧⌘Down"))
        #expect(both.title == "⇧⌘↓" && both.words == "Shift Command Down Arrow")
        #expect(Shortcut("R", "L").title == "R then L")
    }

    // MARK: The app's own shortcuts

    @Test(arguments: KeyCommand.allCases)
    func everyCommandIsDescribed(_ command: KeyCommand) throws {
        let facts = try #require(KeyCommand.all[command])
        #expect(!facts.title.isEmpty && !facts.sections.isEmpty && !facts.places.isEmpty)
        for binding in facts.standard { #expect(!binding.places.isEmpty && binding.places.isSubset(of: facts.places)) }
        #expect(KeyMap().bindings(of: command) == facts.standard)
    }

    @Test func noTwoCommandsHaveTheSameKeys() {
        let keys = KeyMap()
        // As the app comes, R and B are marking buttons wherever photos are judged.
        let marking = ["R", "B"].map { KeyMap.MarkingKey(name: $0, key: $0, places: [.live, .photo, .culling, .card]) }
        for command in KeyCommand.allCases {
            for binding in command.standard {
                let found = keys.conflicts(of: binding.shortcut, for: command, in: binding.places, marking: marking)
                #expect(found.isEmpty, "\(binding.shortcut.title) of \(command.rawValue): \(found)")
            }
        }
        #expect(Set(KeyCommand.allCases.map(\.title)).count == KeyCommand.allCases.count)
    }

    /// One page for a large photo: only the shutter and the way back differ.
    @Test func aLargePhotoHasTheSameKeysEverywhere() {
        for key in ["Right", "Left", "Down", "Up", "N", "G", "⇧G", "F", "K", "C", "D", "V", "⇧C", "I", "H", "E", "J", "Y", "T", "Z", "P", "X", "U", "5", "6"] {
            #expect(command(key, .photo) != nil && command(key, .photo) == command(key, .culling), "\(key)")
        }
    }

    @Test func theSameKeyMeansWhatTheScreenIsFor() {
        #expect(command("I", .live) == .iso && command("I", .photo) == .photoInfo && command("I", .culling) == .photoInfo)
        // I is for the ISO there, and the button is at the same place as on photos.
        #expect(command("⇧I", .live) == .photoInfo && command("⇧I", .photo) == nil)
        for place in [KeyPlace.live, .photo, .culling, .card] { #expect(command("T", place) == .assistants && command("H", place) == .histogram) }
        #expect(command("Down", .grid) == nil && command("Up", .grid) == nil)
        #expect(command("Space", .live) == .takePhoto && command("Space", .culling) == .zoom && command("Space", .grid) == .openLarge)
        #expect(command("Tab", .live) == .switchView && command("Tab", .photo) == .switchView && command("Tab", .culling) == nil)
    }

    @Test func twoKeysMakeOneShortcut() {
        let keys = KeyMap()
        for place in KeyPlace.allCases where place != .importing {
            #expect(command("R L", place) == .rotateLeft && command("R R", place) == .rotateRight)
            #expect(keys.begins(with: "R", in: place) && !keys.begins(with: "L", in: place))
            // R alone is a marking button and no command.
            #expect(command("R", place) == nil)
        }
        #expect(!keys.begins(with: "R", in: .importing))
    }

    // MARK: Changing

    @Test func takesAKeyAwayFromWhereItWas() {
        var keys = KeyMap()
        #expect(keys.conflicts(of: "S", for: .histogram) == [.command(.shutterSpeed, "S")])
        keys.give("S", to: .histogram, insteadOf: "H")
        #expect(command("S", .live, keys) == .histogram && command("H", .live, keys) == nil)
        #expect(keys.shortcuts(for: .shutterSpeed).isEmpty && keys.isChanged(.shutterSpeed) && keys.isChanged(.histogram))
        keys.reset(.shutterSpeed)
        #expect(command("S", .live, keys) == .shutterSpeed && keys.shortcuts(for: .histogram).isEmpty)
        keys.reset(.histogram)
        #expect(keys == KeyMap())
    }

    @Test func givingBackTheSameKeyIsNoChange() {
        var keys = KeyMap()
        keys.give("⌘J", to: .zoom)
        #expect(keys.shortcuts(for: .zoom) == ["Z", "Space", "⌘J"] && keys.isChanged(.zoom))
        // Space still only works while culling.
        #expect(command("Space", .live, keys) == .takePhoto && command("Space", .culling, keys) == .zoom)
        keys.remove("⌘J", from: .zoom)
        #expect(keys == KeyMap())
    }

    @Test func aKeyThatBeginsAnotherShortcutIsInItsWay() {
        var keys = KeyMap()
        #expect(keys.conflicts(of: "R", for: .mirror).contains(.command(.rotateLeft, "R L")))
        #expect(keys.conflicts(of: "S P", for: .mirror) == [.command(.shutterSpeed, "S")])
        #expect(keys.conflicts(of: "R V", for: .mirror).isEmpty)
        keys.give("R", to: .mirror)
        #expect(keys.shortcuts(for: .rotateLeft) == ["⌘L"] && keys.shortcuts(for: .rotateRight) == ["⌘R"])
        // Its own, too.
        keys = KeyMap()
        keys.give("R", to: .rotateLeft)
        #expect(keys.shortcuts(for: .rotateLeft) == ["⌘L", "R"])
    }

    @Test func theMacsOwnKeysAndFixedOnesStay() {
        let keys = KeyMap()
        #expect(keys.conflicts(of: "⌘Q", for: .mirror) == [.system])
        #expect(keys.conflicts(of: "Esc", for: .mirror).contains { if case .fixed = $0 { true } else { false } })
        #expect(!KeyMap.Conflict.system.canGiveWay && KeyMap.Conflict.command(.mirror, "V").canGiveWay)
        // Space selects a shoot during the import only.
        #expect(!keys.conflicts(of: "Space", for: .joinDay).isEmpty && keys.conflicts(of: "Tab", for: .mirror) == [.command(.switchView, "Tab")])
    }

    @Test func markingButtonsHaveTheirKeysToThemselves() {
        let rate = KeyMap.MarkingKey(name: "Rate", key: "R", places: [.live, .photo, .culling, .card]), keys = KeyMap()
        #expect(keys.conflicts(of: "R", for: .mirror, marking: [rate]).contains(.marking(name: "Rate")))
        #expect(keys.conflicts(of: "R V", for: .mirror, marking: [rate]).isEmpty)
        // One may have a key that begins a shortcut of two, but none that a command has.
        #expect(keys.conflicts(of: "R", for: nil, in: rate.places).isEmpty && !keys.conflicts(of: "Z", for: nil, in: rate.places).isEmpty)
        // Only the library's grid has no zones.
        #expect(keys.conflicts(of: "R", for: .smallerPhotos, marking: [rate]).allSatisfy { $0 != .marking(name: "Rate") })
    }

    @Test func menusListenOnlyForKeysThatTypeNothing() {
        var keys = KeyMap()
        #expect(keys.menuKey(for: .newestPhoto) == "⌘Down" && keys.isInMenu("⌘Down"))
        #expect(keys.menuKey(for: .takePhoto) == nil && keys.menuKey(for: .rotateLeft) == "⌘L" && keys.menuKey(for: .setup1) == "⌥1")
        keys.give("⌃⌘T", to: .takePhoto)
        #expect(keys.menuKey(for: .takePhoto) == "⌃⌘T" && command("Space", .live, keys) == .takePhoto)
        keys.give("⌘N", to: .mirror)
        #expect(keys.menuKey(for: .newShoot) == nil && keys.menuKey(for: .mirror) == "⌘N")
    }

    // MARK: Keeping

    @Test func keepsOnlyWhatWasChanged() throws {
        var keys = KeyMap()
        keys.give("⌃1", to: .mirror)
        keys.give("G L", to: .largerPhotos)
        keys.remove("Tab", from: .switchView)
        let data = try JSONEncoder().encode(keys), saved = try JSONDecoder().decode([String: [String]].self, from: data)
        #expect(saved == ["mirror": ["V", "⌃1"], "largerPhotos": ["⌘+", "G L"], "switchView": []])
        #expect(try JSONDecoder().decode(KeyMap.self, from: data) == keys)
    }

    @Test func readsWhatAnotherVersionHasWritten() throws {
        let keys = try JSONDecoder().decode(KeyMap.self, from: Data(#"{"mirror": ["H", "Hyper1"], "fly": ["F"]}"#.utf8))
        #expect(keys.shortcuts(for: .mirror) == ["H"])
        // The person's choice goes before the app's own.
        #expect(command("H", .live, keys) == .mirror && keys.shortcuts(for: .histogram).isEmpty)
    }

    // MARK: Lists

    @Test func listsKeysThatGoOnAsOneLine() throws {
        var keys = KeyMap()
        func line(_ title: String) -> KeyMap.Line? { keys.lines(in: .marks).first { $0.title == title } }
        #expect(try #require(line("1 to 5 stars")).text == "1 to 5" && line("1 star") == nil)
        keys.give("Q", to: .star2, insteadOf: "2")
        #expect(line("1 to 5 stars") == nil && line("1 star")?.text == "1" && line("2 stars")?.text == "Q")
        #expect(keys.lines(in: .photos).first { $0.title == "Zoom in, and back" }?.text == "Z, Space while culling")
    }

    /// Run with UPDATE_README=1 to write the tables anew.
    @Test func theReadmeHasTheSameKeys() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../README.md").standardized
        let text = try String(contentsOf: file, encoding: .utf8)
        let start = try #require(text.range(of: "see Tests/ShortcutsTests -->\n")), end = try #require(text.range(of: "<!-- end of keys -->"))
        let tables = "\n" + KeyMap().markdown + "\n\n"
        if ProcessInfo.processInfo.environment["UPDATE_README"] != nil {
            try text.replacingCharacters(in: start.upperBound..<end.lowerBound, with: tables).write(to: file, atomically: true, encoding: .utf8)
        } else {
            #expect(String(text[start.upperBound..<end.lowerBound]) == tables, "The keys in README.md are old. UPDATE_README=1 swift test --filter theReadmeHasTheSameKeys writes them.")
        }
    }
}
