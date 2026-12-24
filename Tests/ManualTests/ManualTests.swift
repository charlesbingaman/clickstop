import Foundation
@testable import Manual
import Shortcuts
import Testing

@Suite struct ManualTests {
    private let keys = KeyMap()
    private var lines: [(String, Line)] {
        Handbook.articles.flatMap { article in article.blocks.flatMap { block in block.lines.map { (article.id, $0) } } } + Tour.steps.map { ($0.id, $0.text) }
    }

    @Test func linesHaveWordsKeysAndLinks() {
        let line = Line("Press {zoom@live} or {=Esc}, see **Camera > Series** and [Focus](focus). {modes}")
        #expect(line.parts == [
            .text("Press "), .key(.zoom, .live), .text(" or "), .fixed("Esc"), .text(", see "), .strong("Camera > Series"), .text(" and "), .link("Focus", to: "focus"),
            .text(". "), .run(KeyCommand.modes),
        ])
        #expect(line.plain(keys) == "Press Z or Escape, see Camera > Series and Focus. 1 to 9")
        #expect(Line("{nothing} and [half").parts == [.text("{nothing} and [half")])
    }

    @Test func linesShowTheKeysSomeoneChose() {
        var own = keys
        own.give("⇧F5", to: .takePhoto, insteadOf: "Space")
        #expect(Line("Press {takePhoto}.").plain(own) == "Press Shift F5.")
        own.remove("⇧F5", from: .takePhoto)
        #expect(Line("Press {takePhoto}.").plain(own) == "Press a key of your choice.")
    }

    @Test func articlesAreReadPieceByPiece() {
        let article = Article("a", "A", "star", "About.", """
            One line
            and its end.

            ## Heading
            1. First
            2. Second, which
            is longer
            @ star | Title | Text
            - Bullet
            > Tip
            ! takePhoto series
            $ tell application "Clickstop"
            $     take photo
            $ end tell
            """)
        #expect(article.blocks == [
            .text(Line("One line and its end.")), .heading("Heading"), .step(1, Line("First")), .step(2, Line("Second, which is longer")),
            .row(symbol: "star", title: Line("Title"), Line("Text")), .bullet(Line("Bullet")), .tip(Line("Tip")), .keys([.takePhoto, .series]),
            .script("tell application \"Clickstop\"\n    take photo\nend tell"),
        ])
    }

    @Test func everyCommandIsExplained() {
        let explained = Set(Handbook.articles.flatMap(\.commands))
        let missing = KeyCommand.allCases.filter { !explained.contains($0) }
        #expect(missing.isEmpty, "Say in the manual what these do: \(missing.map(\.rawValue))")
    }

    @Test func nothingIsLeftUnread() {
        for (id, line) in lines {
            for part in line.parts {
                // Bold words too: a key between the stars would stay as it is written.
                guard case .text(let words) = part else {
                    if case .strong(let words) = part { #expect(!words.contains { "{}[]|".contains($0) }, "\(id): \(words)") }
                    continue
                }
                #expect(!words.contains { "{}[]|".contains($0) }, "\(id): \(words)")
                #expect(!words.contains("**") && !words.contains("\u{2014}"), "\(id): \(words)")
            }
        }
        for article in Handbook.articles { #expect(!article.blocks.contains(.keys([])), "\(article.id)") }
    }

    @Test func quotesAreCurled() {
        #expect(Line("Say \"Camera, shoot\" or \"next\".").plain(keys) == "Say \u{201C}Camera, shoot\u{201D} or \u{201C}next\u{201D}.")
        #expect(Line("The client's phone").plain(keys) == "The client\u{2019}s phone")
        for article in Handbook.articles { #expect(!(article.title + article.summary).contains { "'\"".contains($0) }, "\(article.id)") }
    }

    @Test func linksLeadSomewhere() {
        #expect(Set(Handbook.articles.map(\.id)).count == Handbook.articles.count)
        for article in Handbook.articles {
            for link in article.blocks.flatMap(\.lines).flatMap(\.links) { #expect(Handbook.article(link) != nil && link != article.id, "\(article.id) to \(link)") }
            if let step = article.step { #expect(Tour.step(step) != nil, "\(article.id) shows \(step)") }
        }
        for step in Tour.steps { #expect(Handbook.article(step.article) != nil, "\(step.id)") }
    }

    /// Inside a sentence a key must not be missing. Commands without one stand in lists.
    @Test func keysInSentencesAreThere() {
        for (id, line) in lines {
            for case .key(let command, let place) in line.parts { #expect(keys.shortcut(for: command, in: place) != nil, "\(id): \(command.rawValue)") }
        }
        // Where a command has other keys in other places, the sentence has to say which.
        for (id, line) in lines {
            for case .key(let command, nil) in line.parts { #expect(Set(command.standard.map(\.places)).count == 1, "\(id): say where \(command.rawValue) is pressed") }
        }
    }

    @Test func searchFindsTheRightPage() {
        let index = Handbook.Index()
        #expect(index.find("focus stack").first?.id == "series")
        #expect(index.find("how do I rename files").first?.id == "names")
        #expect(index.find("histo").first?.id == "light")
        #expect(index.find("overhead").first?.id == "food")
        #expect(index.find("lightroom").first?.id == "lightroom")
        #expect(index.find("backup").first?.id == "safety")
        #expect(index.find("eyes closed").contains { $0.id == "suggestions" })
        #expect(index.find("xyzzy").isEmpty && index.find(" ").isEmpty)
    }

    /// Run with UPDATE_MANUAL=1 to write the file anew.
    @Test func theFileOnTheWebIsTheSame() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../docs/manual.md").standardized
        let text = Handbook.markdown()
        if ProcessInfo.processInfo.environment["UPDATE_MANUAL"] != nil {
            try text.write(to: file, atomically: true, encoding: .utf8)
        } else {
            #expect(try String(contentsOf: file, encoding: .utf8) == text, "docs/manual.md is old. UPDATE_MANUAL=1 swift test --filter theFileOnTheWebIsTheSame writes it.")
        }
    }
}

@Suite struct TourTests {
    @Test(arguments: MainUse.allCases) func everyUseHasAWholeTour(_ use: MainUse) {
        let chapters = Tour.chapters(for: use), steps = chapters.flatMap(\.steps)
        #expect(Set(steps.map(\.id)).count == steps.count, "A step comes twice")
        #expect(Set(chapters.map(\.id)).count == chapters.count)
        #expect(chapters.allSatisfy { $0.steps.count <= 9 }, "A chapter is too long to do in one go")
        #expect(use == .importing ? chapters[0].id == "importing" : chapters[1].id == "special-\(use.rawValue)")
        #expect(use.keys.count >= 9 && use.keys.allSatisfy { !$0.standard.isEmpty })
        #expect(use.article.step.map { Tour.place(of: $0, for: use) != nil } == true, "Its page shows a step that is not in its tour")
    }

    @Test func everyStepIsInATour() {
        let used = Set(MainUse.allCases.flatMap { Tour.chapters(for: $0) }.flatMap(\.steps).map(\.id))
        #expect(Tour.steps.map(\.id).filter { !used.contains($0) } == [])
    }

    @Test func goals() {
        var start = TourState()
        start[.photos] = "2"
        start[has: .grid] = true
        var now = start
        #expect(!Goal.more(.photos, 1).isMet(from: start, now: now) && !Goal.change([.photos, .grid]).isMet(from: start, now: now))
        #expect(Goal.on(.grid).isMet(from: start, now: now) && Goal.off(.zoom).isMet(from: start, now: now))
        now[.photos] = "3"
        now[has: .grid] = false
        #expect(Goal.more(.photos, 1).isMet(from: start, now: now) && !Goal.more(.photos, 2).isMet(from: start, now: now))
        #expect(Goal.change([.grid]).isMet(from: start, now: now) && Goal.off(.grid).isMet(from: start, now: now))
    }

    @Test func theLastClickMayTakeAwayWhatAStepNeeded() throws {
        var start = TourState()
        for fact in [TourState.Fact.connected, .focusBar] { start[has: fact] = true }
        start[.exposure] = "1/125 f/8"
        var now = start
        now[has: .focusBar] = false
        let farEnd = try #require(Tour.step("stack-far")), dial = try #require(Tour.step("dial"))
        #expect(!farEnd.isDone(from: start, now: now), "The focus controls were closed, and there is no stack")
        now[.series] = "5 photos"
        #expect(farEnd.isDone(from: start, now: now))
        now[has: .connected] = false
        now[.exposure] = ""
        #expect(!dial.isDone(from: start, now: now), "The camera is gone, and nobody turned a dial")
    }

    @Test func anOpenPanelIsNotLeftBehind() throws {
        var now = TourState()
        for fact in [TourState.Fact.choosesControls, .clientPanel, .library] { now[has: fact] = true }
        #expect(try #require(Tour.step("own-dials")).isInUse(now) && #require(Tour.step("client")).isInUse(now))
        #expect(try !#require(Tour.step("library")).isInUse(now))
        now[has: .choosesControls] = false
        #expect(try !#require(Tour.step("own-dials")).isInUse(now))
    }
}

@Suite struct DrillTests {
    private let keys = KeyMap()

    @Test func aRightKeyGoesOn() {
        var drill = Drill([.takePhoto, .recordMovie, .pick, .takePhoto], keys)
        #expect(drill.count == 2, "Without a key, and twice")
        #expect(drill.press(["Space"], keys) == .right)
        #expect(drill.command == .pick && drill.done == 1)
        #expect(drill.press(["P"], keys) == .right)
        #expect(drill.command == nil && drill.done == 2 && drill.knownAtOnce == 2)
    }

    @Test func aWrongKeySaysWhatItIsAndAMissedOneComesBack() {
        var drill = Drill([.zoom, .pick], keys)
        #expect(drill.press(["H"], keys) == .wrong(.histogram))
        drill.reveal()
        #expect(drill.isRevealed && drill.press(["Z"], keys) == .right)
        #expect(drill.command == .pick && drill.done == 0)
        #expect(drill.press(["P"], keys) == .right)
        #expect(drill.command == .zoom && !drill.isRevealed)
        #expect(drill.press(["Z"], keys) == .right)
        #expect(drill.command == nil && drill.knownAtOnce == 1 && drill.missed == [.zoom])
    }

    @Test func twoKeysOneAfterTheOther() {
        var drill = Drill([.rotateLeft, .rotateRight], keys)
        #expect(drill.press(["R"], keys) == .half)
        #expect(drill.press(["L"], keys) == .right)
        #expect(drill.press(["⌘R"], keys) == .right, "The other shortcut counts too")
    }
}
