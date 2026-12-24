import AppKit
import Foundation
import Manual
import Shortcuts
import Testing
@testable import Clickstop

@MainActor
struct HelpTests {
    /// A store that nothing else uses. With a place for a name it is written there and not among the user's own settings.
    private func store() throws -> UserDefaults {
        let name = FileManager.default.temporaryDirectory.appendingPathComponent("app.opentether.tests.\(UUID().uuidString)").path
        let store = try #require(UserDefaults(suiteName: name))
        store.removePersistentDomain(forName: name)
        return store
    }

    @Test func everySymbolExists() {
        var symbols = Set(Handbook.articles.map(\.symbol) + MainUse.allCases.map(\.symbol) + MainUse.allCases.flatMap { Tour.chapters(for: $0).map(\.symbol) })
        for case .row(let symbol, _, _) in Handbook.articles.flatMap(\.blocks) { symbols.insert(symbol) }
        symbols.formUnion(["signpost.right", "keyboard", "keyboard.badge.eye", "questionmark.circle", "lightbulb", "checkmark.seal"])
        let missing = symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        #expect(missing.isEmpty, "\(missing.sorted())")
    }

    @Test func goesBackAndForward() throws {
        let help = HelpDesk(store: try store())
        help.go(to: .article("dials"))
        help.go(to: .practice)
        help.goBack()
        #expect(help.page == .article("dials"))
        help.goBack()
        #expect(help.page == .start)
        help.goForward()
        #expect(help.page == .article("dials"))
        // A new way ends the old one.
        help.go(to: .article("modes"))
        #expect(help.ahead.isEmpty)
    }

    @Test func keepsWhatWasLearned() throws {
        let store = try store()
        let help = HelpDesk(store: store)
        help.use = .food
        #expect(help.firstStep(for: .food) == "place")
        help.learn("place")
        #expect(help.firstStep(for: .food) == "name")
        // The practice copy is another process with the same store.
        let other = HelpDesk(store: store)
        #expect(other.use == .food)
        other.learn("name")
        help.learn("dial")
        #expect(HelpDesk(store: store).learned == ["place", "name", "dial"])
    }

    @Test func beginsAgainAfterTheLastStep() throws {
        let help = HelpDesk(store: try store())
        for step in Tour.chapters(for: .products).flatMap(\.steps) { help.learn(step.id) }
        #expect(help.hasFinished)
        #expect(help.firstStep(for: .products) == "place")
    }

    @Test func remembersMissedKeysUntilTheyAreKnown() throws {
        let store = try store()
        let help = HelpDesk(store: store), keys = KeyMap(), commands: [KeyCommand] = [.takePhoto, .zoom]
        var drill = Drill(commands, keys)
        drill.reveal()
        help.finish(drill, of: commands)
        #expect(HelpDesk(store: store).missed == [.takePhoto])
        help.finish(Drill(commands, keys), of: commands)
        #expect(help.missed.isEmpty)
    }

    @Test func theCardKeepsClear() {
        let room = CGRect(x: 0, y: 0, width: 1500, height: 860), size = CGSize(width: 330, height: 220), picture = CGRect(x: 12, y: 150, width: 1200, height: 700)
        func place(_ spot: CGRect?, _ others: [CGRect] = []) -> CGRect {
            CGRect(origin: TourPanels.place(for: size, spot: spot, picture: picture, isPhotoOpen: false, room: room, others: others), size: size)
        }
        // A dial at the right edge has the card at its left.
        let dial = CGRect(x: 1230, y: 400, width: 250, height: 90)
        #expect(place(dial).maxX < dial.minX)
        #expect(!place(dial).intersects(dial))
        // One beside the picture's own buttons does not push the card onto them.
        let buttons = CGRect(x: picture.maxX - 70, y: 560, width: 55, height: 270)
        #expect(!place(CGRect(x: 1230, y: 560, width: 250, height: 280)).intersects(buttons))
        // In the library and the import the first photos and names stay free, and so do the lists beside them.
        let below = CGRect(origin: TourPanels.place(for: size, spot: nil, picture: nil, isPhotoOpen: false, room: room, others: []), size: size)
        #expect(below.maxY < room.midY && below.minX > 250 && below.maxX < room.maxX - 340)
        // The live view has it in a corner.
        #expect(picture.contains(place(picture)))
        // A popover below the toolbar pushes it away.
        let popover = CGRect(x: 20, y: 500, width: 360, height: 340)
        #expect(!place(CGRect(x: 60, y: 870, width: 40, height: 30), [popover]).intersects(popover))
        // It goes to a corner without the histogram then, but rather lies on that than on the popover.
        let histogram = CGRect(x: 28, y: 165, width: 284, height: 184)
        func place(beside popover: CGRect) -> CGRect {
            CGRect(origin: TourPanels.place(for: size, spot: picture, picture: picture, histogram: histogram, isPhotoOpen: false, room: room, others: [popover]), size: size)
        }
        #expect(!place(beside: popover).intersects(histogram) && !place(beside: popover).intersects(popover))
        let wide = CGRect(x: 420, y: 0, width: 1080, height: 860)
        #expect(!place(beside: wide).intersects(wide))
        // The sheet for a new shoot leaves no free place in a small window. Its first fields must stay in sight.
        let sheet = CGRect(x: 306, y: 150, width: 900, height: 645), small = CGRect(x: 0, y: 0, width: 1512, height: 893)
        let beside = CGRect(origin: TourPanels.place(for: size, spot: nil, picture: picture, isPhotoOpen: false, room: small, others: [sheet]), size: size)
        #expect(beside.maxY < sheet.midY)
        for spot in [dial, picture, nil] { #expect(room.contains(place(spot))) }
    }
}
