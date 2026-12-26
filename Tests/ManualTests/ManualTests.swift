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

/// Questions in everyday words, and the pages where the answer stands. None of them is written down in `Questions` word for word on purpose.
@Suite struct AnswerTests {
    static let index = Handbook.Index()

    static let asked: [(question: String, pages: String)] = [
        ("computer won't recognize the camera", "trouble-camera,connect"),
        ("do I need to install Canon software", "connect"),
        ("app says my camera isn't responding", "trouble-camera"),
        ("can I tether over wifi", "wireless"),
        ("pairing with the Mac fails", "wireless,trouble-camera"),
        ("how far away can I be with wifi", "wireless,trouble-camera"),
        ("nothing on the screen just black", "trouble-camera"),
        ("do the raws stay on the card", "safety,wireless,camera-settings,trouble-copying,first-shoot,take"),
        ("where can I see my pictures on disk", "copies,shoots"),
        ("change where the photos are stored", "shoots,safety,folders,names"),
        ("how do I add the client's name to the filename", "names"),
        ("photographer credit in metadata", "photo-info"),
        ("pictures are blurry", "focus,suggestions,trouble-shutter,look"),
        ("switch off autofocus", "take,focus,camera-settings"),
        ("shutter button does nothing", "trouble-shutter"),
        ("how to fire the shutter with the keyboard", "take"),
        ("countdown before the photo is taken", "series,phone,camera-settings"),
        ("take a picture every minute", "series"),
        ("everything in focus from front to back", "series,products"),
        ("long exposures over 30 seconds", "series"),
        ("picture has a blue cast", "color,adjust,light"),
        ("set the kelvin value", "color,dials,adjust"),
        ("make a photo lighter", "adjust"),
        ("apply one edit to the whole shoot", "adjust"),
        ("revert to the original look", "adjust"),
        ("cut the photo to a square", "adjust,grid-lines"),
        ("rule of thirds overlay", "grid-lines"),
        ("overexposed areas warning", "light"),
        ("is my exposure right", "light,modes"),
        ("how to tell if skin tones are correct", "light,portraits"),
        ("show the last shot as a ghost image", "picture-overlay"),
        ("live view is upside down", "zoom,vertical"),
        ("filmstrip jumps to the side when I open a tall photo", "vertical,layout,culling"),
        ("pick the winners quickly", "culling,marking-buttons,marks"),
        ("undo a rating", "marks"),
        ("hide photos that are rejected", "library,search,marks"),
        ("find pictures with a red dress", "search"),
        ("the Mac's guesses about best photos are bad", "suggestions"),
        ("somebody blinked in the group picture", "group-shots,groups,suggestions"),
        ("light stand got bumped", "set-watch"),
        ("let the customer choose favorites on an iPad", "client"),
        ("use my phone as a remote", "phone"),
        ("what's the code on the phone page for", "phone,client"),
        ("send full resolution files to a retoucher", "copies,export"),
        ("make a jpeg for whatsapp", "export"),
        ("photos aren't appearing in Lightroom", "trouble-lightroom,lightroom"),
        ("apply my preset in Lightroom automatically", "lightroom"),
        ("bring in photos I already took", "import"),
        ("does importing erase the card", "import,safety"),
        ("only import the good ones", "import-cull"),
        ("automate something after each shot", "automation"),
        ("remap a key", "shortcuts"),
        ("which key shows the histogram", "light,screen,shortcuts,command-box"),
        ("turn the interface black", "appearance"),
        ("make the live view larger", "layout,zoom"),
        ("I see too many buttons", "screen,layout,dials"),
        ("store my camera setup for next week", "setups"),
        ("hook up two bodies", "cameras"),
        ("how do I film a clip", "movies"),
        ("hands are dirty can I speak commands", "voice,food"),
        ("stop it from listening", "voice"),
        ("sketch on a photo", "drawing"),
        ("swap the backdrop", "client-preview"),
        ("where are the logs", "report"),
        ("show me how the app works", "learn"),
        ("scan the product code for the name", "shoots,artwork"),
        ("swipe to the next picture", "pointer,culling"),
        ("what is a pick", "marks"),
        ("why is my live view black", "trouble-camera"),
        ("how do I get my photos into Lightroom", "lightroom,export"),
        ("can I shoot without a cable", "wireless,phone,connect"),
        ("which cameras work with this app", "connect"),
        ("where are my photos saved", "shoots,safety,names"),
        ("will it delete photos from my memory card", "safety,import,first-shoot"),
        ("how do I make a backup while shooting", "safety"),
        ("I want my files to be named differently", "names"),
        ("where do I put my name so it's in every photo", "photo-info"),
        ("nothing happens when I press the space bar", "trouble-shutter"),
        ("why are my photos coming in so slowly", "trouble-copying"),
        ("a photo is missing, how do I get it back", "trouble-copying,safety"),
        ("how do I know if the picture is sharp", "focus,look,culling"),
        ("how do I shoot a time lapse", "series"),
        ("does the app blend the focus stack", "series"),
        ("how do I shoot HDR brackets", "series"),
        ("my colors look too orange, how do I fix that", "color,adjust"),
        ("do my edits change the original raw file", "adjust"),
        ("how do I send a photo to a client", "export,client"),
        ("how do I show the pictures on a second monitor", "client"),
        ("can I control the camera from my iPhone", "phone"),
        ("what does the orange triangle mean", "set-watch,dust,group-shots,screen"),
        ("what are the blue areas in my photo", "light"),
        ("can I add my own guide lines", "grid-lines"),
        ("how do I get rid of the bad ones", "marks,culling,import-cull"),
        ("show me only photos with five stars", "search,library"),
        ("why does it ask for permission to use a removable volume", "connect"),
        ("how do I see all keyboard shortcuts", "shortcuts"),
        ("how do I put the filmstrip on the side", "layout,vertical"),
        ("why can't I change the shutter speed", "modes,trouble-shutter,dials"),
        ("how does the voice control work", "voice"),
        ("does the voice control send recordings to the internet", "voice"),
        ("how do I know if a flash didn't fire", "set-watch"),
        ("how do I remove the background", "client-preview"),
        ("how do I record a video", "movies"),
        ("can I use two cameras at the same time", "cameras"),
        ("how do I turn the picture upright", "zoom,vertical"),
        ("how do I compare two photos side by side", "look,culling"),
        ("does the AI delete photos", "suggestions,marks"),
        ("how do I report a bug", "report"),
        ("the battery is almost empty, what happens", "trouble-camera"),
        ("how do I switch to the next product", "shoots,first-shoot"),
        ("is there a tutorial", "learn"),
        ("does it need the internet", "wireless,client,voice,command-box"),
        ("how do I open a photo in Photoshop", "copies,export"),
        ("how do I make the jpegs smaller", "export,camera-settings"),
        ("how do I only copy the jpegs to the mac", "trouble-copying,camera-settings,wireless"),
        ("how do I move the lens without touching the camera", "focus"),
        ("how do I match the light with yesterday's photo", "light,set-watch,picture-overlay"),
        ("how do I put my layout on top of the picture", "picture-overlay"),
        ("scrolling changes my dials by accident", "pointer,dials"),
        ("how do I shoot a burst", "take,camera-settings"),
        ("how do I see the battery level", "connect,look,trouble-camera"),
        ("what is the reference photo", "set-watch"),
        ("why does the big photo disappear after two seconds", "look"),
        ("who can see the photos when I share them", "client,phone"),
        ("my camera isn't being detected", "trouble-camera,connect"),
        ("the live view is laggy", "wireless,trouble-camera"),
        ("how can I make the picture bigger on screen", "zoom,layout,screen"),
        ("where do I find the raw files on my hard drive", "shoots,copies,names"),
        ("can I choose photos before copying them off the card", "import-cull,import"),
        ("what happens if my hard drive gets full", "trouble-copying,safety"),
        ("the image is sideways", "zoom,vertical"),
        ("how do I brighten a dark picture", "adjust"),
        ("how do I compare my shot to the reference", "set-watch"),
        ("how do I use the waveform", "light"),
        ("how do I talk to the app", "voice,command-box"),
        ("how do I turn off the sounds it makes", "voice"),
        ("what size are the exported files", "export"),
        ("Lightroom says the plugin is disabled", "trouble-lightroom"),
        ("what is aperture priority", "modes"),
        ("how can I see how much is in focus", "focus"),
        ("how do I take photos automatically every ten seconds", "series"),
        ("can I hide the panels", "screen,layout,appearance"),
        ("how do I make a button for five stars", "marking-buttons"),
        ("how do I see faces up close", "culling,group-shots"),
        ("how do I get back a photo I rejected", "marks"),
        ("how do I give feedback", "report"),
        ("how do I add arrows to a picture", "drawing"),
        ("how do I use the practice camera", "learn"),
    ]
    static let unanswered = [
        "how do I book a flight",
        "does it do face swap",
        "recommend a lens for portraits",
        "how do I cook a steak",
        "is there an Android version of the app",
        "can I pay by invoice",
        "how do I blur the license plate",
        "what is the capital of France",
        "can I scan film negatives",
        "how do I connect a printer",
        "make a panorama",
        "how do I print a photo to my Epson",
        "what is the price of a subscription",
        "how do I post to Instagram",
        "can I fly a drone with it",
        "who won the football game",
        "how do I order a pizza",
        "does it work on Windows",
        "can I remove a person's wrinkles",
        "how do I update the firmware",
        "how do I add a watermark",
        "how do I cancel my account",
        "what's the weather tomorrow",
        "how do I add music to a slideshow",
        "how do I share to Dropbox",
        "why is the sky blue",
        "can I edit videos",
        "how do I calibrate my monitor",
        "how do I tag the GPS location",
        "how do I log in",
        "does it work with Capture One",
        "how much does it cost",
        "how do I retouch skin",
        "can I make a photo book",
        "how do I install Photoshop",
        "who made this app",
        "how do I change my password",
        "where can I buy a tripod",
        "does it have a mobile app",
        "translate this to French",
    ]

    /// A few may go wrong, because nobody can foresee every way to ask. If many do, something is broken.
    @Test func findsTheAnswer() {
        var first = 0, missed: [String] = []
        for (question, pages) in Self.asked {
            let right = Set(pages.split(separator: ",").map(String.init)), found = Self.index.answers(to: question).map(\.article.id)
            if let best = found.first, right.contains(best) { first += 1 }
            if right.isDisjoint(with: found) { missed.append("\(question): \(found)") }
        }
        #expect(first * 100 >= Self.asked.count * 90, "\(first) of \(Self.asked.count)")
        #expect(missed.count * 100 <= Self.asked.count * 5, "\(missed)")
    }

    @Test func saysSoIfThereIsNoAnswer() {
        let wrong = Self.unanswered.filter { !Self.index.answers(to: $0, isSure: true).isEmpty }
        #expect(wrong.count * 100 <= Self.unanswered.count * 25, "\(wrong)")
        #expect(Self.index.answers(to: "").isEmpty && Self.index.answers(to: "how do I").isEmpty && Self.index.answers(to: "xyzzy plugh").isEmpty)
    }

    /// A page or a heading with a new name must not lose its questions.
    @Test func everyQuestionHasItsPassage() {
        let all = Answers(KeyMap()).every
        for line in Questions.all.split(separator: "\n") {
            let name = line.range(of: ": ").map { String(line[..<$0.lowerBound]) } ?? String(line)
            #expect(Answers.place(of: name, all) != nil, "\(name)")
        }
        var lost: [String] = []
        for (place, question) in Answers.known(all) where !Self.index.answers(to: question).contains(where: { $0.article.id == all[place].article.id }) { lost.append("\(question): \(all[place].id)") }
        #expect(lost.isEmpty, "\(lost)")
    }

    @Test func showsThePassageAsItStands() {
        let answer = Self.index.answers(to: "why is my live view black").first
        #expect(answer?.article.id == "trouble-camera" && answer?.title == "The live view is black" && answer?.text.hasPrefix("Take the lens cap off") == true)
        if let answer, case .text(let line) = answer.article.blocks[answer.block] { #expect(line.plain(KeyMap()) == answer.text) } else { Issue.record("Not at its place") }
        // With the keys as signs, and named by its command where only a key stands before it.
        #expect(Self.index.answers(to: "what are the red areas on the picture").first.map { $0.title == KeyCommand.highlights.title } == true)
    }

    @Test func goesAlongWithTyping() {
        #expect(Self.index.answers(to: "how do i crop a pho").first?.article.id == "adjust")
        #expect(Self.index.answers(to: "how do i conect my camra").first?.article.id == "connect")
        // Words alone are looked up as before, and a question is answered.
        #expect(Self.index.search("lightroom").first.map { $0.answer == nil && $0.article.id == "lightroom" } == true)
        #expect(Self.index.search("how do I rename files").first?.answer?.article.id == "names")
        #expect(Self.index.search("how do I order a pizza").isEmpty)
    }
}
