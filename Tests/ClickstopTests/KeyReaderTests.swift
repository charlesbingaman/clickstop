import AppKit
import Library
import Shoots
import Shortcuts
import Testing
@testable import Clickstop

/// What a press means on a screen. The numbers of the keys are those of a US keyboard.
@MainActor @Suite struct KeyReaderTests {
    private let settings = ScreenSettings(), reader = KeyReader()
    private let marks = MarkBook(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/marks.json"))

    private static let codes: [String: UInt16] = ["R": 15, "L": 37, "S": 1, "Z": 6, "B": 11, "G": 5, "1": 18, "2": 19, "/": 44, "Up": 126]

    private func press(_ key: String, _ held: NSEvent.ModifierFlags = [], at time: TimeInterval, isRepeat: Bool = false) -> NSEvent {
        let small = key == "Up" ? "\u{F700}" : key.lowercased(), shifted = key == "/" ? "?" : small.uppercased()
        let typed = held.contains(.shift) ? shifted : small
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: held, timestamp: time, windowNumber: 0, context: nil, characters: typed,
                                charactersIgnoringModifiers: typed, isARepeat: isRepeat, keyCode: Self.codes[key]!)!
    }

    private func desk() -> PhotoDesk {
        let desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        desk.fill((0..<3).map { index in
            CullItem(PhotoRecord(id: URL(fileURLWithPath: "/shoot/P\(index)"), files: [], size: 1, modified: Date(), facts: PhotoFacts())) { _ in nil }
        })
        return desk
    }

    /// The command, "used" or nothing.
    private func read(_ event: NSEvent, _ place: KeyPlace, _ desk: PhotoDesk?) -> String? {
        switch reader.read(event, in: place, desk, settings) {
        case .command(let command): command.rawValue
        case .used: "used"
        case .nothing: nil
        }
    }

    @Test func rThenLRotatesTheLiveViewAndLeavesNoMarkingBehind() {
        let desk = desk()
        // The live view stays while the second key may still come.
        #expect(read(press("R", at: 10), .live, desk) == "used" && desk.markSet == nil && desk.current == nil)
        #expect(read(press("L", at: 10.2), .live, desk) == "rotateLeft" && desk.markSet == nil && desk.current == nil)
        #expect(read(press("R", at: 20), .live, desk) == "used" && read(press("R", at: 20.2), .live, desk) == "rotateRight" && desk.current == nil)
    }

    @Test func rAloneOpensTheNewestPhotoFromTheLiveView() async throws {
        let desk = desk()
        _ = read(press("R", at: 10), .live, desk)
        for _ in 0..<300 where desk.current == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(desk.current?.name == "P0" && desk.markSet == 0)
        // Someone slower gets the live view back.
        #expect(read(press("L", at: 10.6), .photo, desk) == "rotateLeft" && desk.markSet == nil && desk.current == nil)
        // Another key does not have to wait: R and 2 give three stars.
        _ = read(press("R", at: 20), .live, desk)
        #expect(read(press("2", at: 20.1), .live, desk) == "used" && desk.current?.name == "P0" && marks[desk.items[0].id].stars == 3)
    }

    @Test func rAloneStillMarks() {
        let desk = desk()
        desk.show(at: 1)
        #expect(read(press("R", at: 10), .photo, desk) == "used" && desk.markSet == 0)
        // Too late for a shortcut of two, so it is R once more.
        #expect(read(press("R", at: 12), .photo, desk) == "used" && desk.markSet == nil && desk.current?.name == "P1")
        _ = read(press("R", at: 20), .photo, desk)
        _ = read(press("2", at: 20.3), .photo, desk)
        #expect(desk.markSet == 0 && marks[desk.items[1].id].stars == 3)
    }

    @Test func rotatingPutsBackTheZonesThatWereThere() {
        let desk = desk()
        desk.show(at: 1)
        _ = read(press("B", at: 10), .photo, desk)
        #expect(desk.markSet == 1)
        _ = read(press("R", at: 20), .photo, desk)
        #expect(desk.markSet == 0)
        #expect(read(press("R", at: 20.4), .photo, desk) == "rotateRight" && desk.markSet == 1 && desk.current?.name == "P1")
    }

    @Test func holdingAKeyIsNotPressingItTwice() {
        #expect(read(press("R", at: 10), .grid, nil) == "used")
        #expect(read(press("R", at: 10.4, isRepeat: true), .grid, nil) != "rotateRight")
        #expect(read(press("Z", at: 20), .photo, nil) == "zoom" && read(press("Z", at: 20.5, isRepeat: true), .photo, nil) == "used")
    }

    @Test func shiftMayBeNeededForASign() {
        #expect(read(press("/", .shift, at: 10), .live, nil) == "help" && read(press("/", at: 11), .live, nil) == "depth")
        #expect(read(press("G", .shift, at: 12), .culling, nil) == "overlays" && read(press("G", at: 13), .culling, nil) == "backToLibrary")
        // Without a command of its own, Shift changes nothing.
        #expect(read(press("Z", .shift, at: 14), .live, nil) == "zoom")
        #expect(KeyStroke.typed(press("/", .shift, at: 15), settings.keys) == "?" && KeyStroke.typed(press("G", .shift, at: 16), settings.keys) == "⇧G")
    }

    @Test func aChangedShortcutWorksAtOnceAndCanBeUndone() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        settings.changeKeys("Change Shortcut", undo: undo) { $0.give("G G", to: .mirror, insteadOf: "V") }
        undo.endUndoGrouping()
        #expect(read(press("G", at: 10), .live, nil) == "used" && read(press("G", at: 10.2), .live, nil) == "mirror")
        undo.undo()
        #expect(settings.keys == KeyMap() && read(press("G", at: 20), .live, nil) == "overlays")
    }

    @Test func aMarkingButtonGetsAKeyInOneStep() {
        let undo = UndoManager(), before = settings.choices.markSets
        undo.groupsByEvent = false
        var keys = settings.keys
        keys.remove("E", from: .highlights)
        undo.beginUndoGrouping()
        settings.changeMarkingKey(of: 0, zone: nil, to: "E", keys, undo: undo)
        undo.endUndoGrouping()
        #expect(settings.choices.markSets[0].key == "E" && settings.keys.shortcuts(for: .highlights).isEmpty)
        undo.undo()
        #expect(settings.choices.markSets == before && settings.keys == KeyMap())
        undo.redo()
        #expect(settings.choices.markSets[0].key == "E" && settings.keys.shortcuts(for: .highlights).isEmpty)
        undo.undo()
        // A zone that is gone by the time of the undo is left alone.
        settings.changeMarkingKey(of: 0, zone: 99, to: "E", keys, undo: nil)
        #expect(settings.choices.markSets == before)
    }

    @Test func everyCommandDoesSomething() {
        let desk = desk()
        desk.show(at: 1)
        #expect(desk.perform(.star4, settings) && marks[desk.items[1].id].stars == 4)
        #expect(desk.perform(.nextPhoto, settings) && desk.current?.name == "P2" && !desk.perform(.newShoot, settings))
        // What is chosen from the menu bar is the same as with a key.
        #expect(KeyCommand(MarkAction.stars(4)) == .star4 && KeyCommand(.iso) == .iso)
    }
}
