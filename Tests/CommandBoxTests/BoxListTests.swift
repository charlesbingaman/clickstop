import Foundation
import Assist
import Cameras
@testable import CommandBox
import Shoots
import Shortcuts
import Testing

@Suite struct BoxListTests {
    private let list = BoxList()

    static var stock: BoxStock {
        var stock = BoxStock()
        stock.isConnected = true
        func values(_ names: [String]) -> [SettingValue] { names.map { SettingValue($0) } }
        stock.choices = [
            .mode: values(["M", "Av", "Tv", "P", "Fv", "Bulb"]),
            .aperture: [2.8, 4, 5.6, 8, 11, 16].map { SettingValue("f/\($0 == $0.rounded() ? String(Int($0)) : String($0))", amount: $0) },
            .iso: [SettingValue("Auto")] + [100, 200, 400, 800, 1600].map { SettingValue(String(Int($0)), amount: $0) },
            .shutterSpeed: [60, 125, 250, 500].map { SettingValue("1/\(Int($0))", amount: 1 / $0) },
            .quality: values(["RAW", "cRAW", "RAW + JPEG L", "JPEG L", "JPEG S"]),
            .drive: values(["Single", "High-Speed Continuous", "Low-Speed Continuous", "Self-Timer 10 s"]),
            .whiteBalance: values(["Auto", "Daylight", "Shade", "Tungsten", "Kelvin"]), .focusArea: values(["Spot AF", "1-Point AF", "Face + Tracking"]),
        ]
        stock.values = [.aperture: SettingValue("f/5.6", amount: 5.6), .iso: SettingValue("400", amount: 400), .whiteBalance: SettingValue("Auto")]
        stock.isOn = { [.peaking: false, .overlays: true, .histogram: true][$0] }
        stock.entries = [.init("look Dark", "Dark Appearance", "moon", detail: "Appearance", words: "dark mode theme"), .init("setup 1", "Portrait", "bookmark", detail: "Setup")]
        return stock
    }

    @Test func everyCommandIsInTheBoxOrLeftOutOnPurpose() {
        for command in KeyCommand.allCases { #expect((CommandName.of(command) != nil) != CommandName.leftOut.contains(command), "\(command)") }
        let names = KeyCommand.allCases.compactMap { CommandName.of($0)?.title }
        #expect(Set(names).count == names.count)
        for setting in CameraSetting.allCases { #expect(CommandName.title(of: setting) != setting.rawValue) }
    }

    /// Its own name finds each command first.
    @Test func everyNameFindsItsCommand() {
        for command in KeyCommand.allCases {
            guard let name = CommandName.of(command) else { continue }
            let rows = list.rows(for: name.title, Self.stock)
            let wish = CommandName.settings[command].map(Wish.choose)
            let place = rows.firstIndex { $0.command == command || $0.wishes.first == wish }
            #expect(place == 0, "\(name.title): \(rows.prefix(3).map(\.title))")
        }
    }

    /// Words that someone might type who does not know what it is called here.
    @Test(arguments: [
        ("zebra", KeyCommand.highlights), ("overexposed", .highlights), ("black and white", .mono), ("onion skin", .pictureOverlay), ("second screen", .clientDisplay), ("external monitor", .clientDisplay), ("ipad", .phoneRemote),
        ("remote", .phoneRemote), ("wifi", .wireless), ("wi-fi", .wireless), ("export", .export), ("lightroom", .sendToLightroom), ("hotkeys", .help), ("tutorial", .tour), ("sd card", .importPhotos),
        ("histgram", .histogram), ("foucs peaking", .peaking), ("peak", .peaking), ("gray card", .neutral), ("dof", .depth), ("flip", .mirror), ("annotate", .draw), ("dust", .findFlaws), ("finder", .showInFinder),
        ("qr code", .barcodes), ("rule of thirds", .overlays), ("bracketing", .series), ("intervalometer", .series), ("loupe", .zoom), ("save preset", .saveSetup), ("import", .importPhotos), ("exif", .photoInfo),
    ])
    func otherWordsFindIt(_ text: String, _ command: KeyCommand) {
        let rows = list.rows(for: text, Self.stock)
        // Words such as "bracketing" are plans of their own, and the first line opens the panel for them.
        let opensPanel = if case .setUp? = rows.first?.wishes.first { command == .series } else { false }
        #expect(opensPanel || rows.prefix(2).contains { $0.command == command }, "\(rows.prefix(4).map(\.title))")
    }

    @Test func offersValues() {
        #expect(list.rows(for: "raw", Self.stock).first?.wishes == [.value(.quality, SettingValue("RAW"))])
        #expect(list.rows(for: "high speed", Self.stock).first?.wishes == [.value(.drive, SettingValue("High-Speed Continuous"))])
        #expect(list.rows(for: "drive single", Self.stock).first?.wishes == [.value(.drive, SettingValue("Single"))])
        #expect(list.rows(for: "400", Self.stock).first?.wishes == [.value(.iso, SettingValue("400"))])
        #expect(list.rows(for: "aperture", Self.stock).first?.wishes == [.choose(.aperture)])
        let all = list.rows(for: "", in: .aperture, Self.stock)
        #expect(all.map(\.title) == ["f/2.8", "f/4", "f/5.6", "f/8", "f/11", "f/16"] && all.filter(\.isNow).map(\.title) == ["f/5.6"])
        #expect(list.rows(for: "11", in: .aperture, Self.stock).first?.title == "f/11")
        #expect(list.rows(for: "250", in: .shutterSpeed, Self.stock).first?.title == "1/250")
        #expect(list.rows(for: "tung", in: .whiteBalance, Self.stock).first?.title == "Tungsten")
    }

    @Test func theSentenceComesFirst() {
        let row = list.rows(for: "f8, iso 100", Self.stock)[0]
        #expect(row.title == "Aperture f/8, ISO 100" && row.detail == "Now f/5.6, ISO 400" && row.note == nil && row.isPossible, "\(row)")
        #expect(list.rows(for: "take three photos", Self.stock)[0].title == "Take 3 photos")
        // A series can be looked at before it starts.
        let stack = list.rows(for: "focus stack, front to back, 20 photos", Self.stock)
        #expect(stack[0].title == "Focus stack, 20 photos, near to far, small steps")
        #expect({ if case .setUp(let plan) = stack[1].wishes[0] { plan.stackCount == 20 } else { false } }())
        // One word is too little to start photos without end.
        #expect({ if case .setUp(let plan) = list.rows(for: "timelapse", Self.stock)[0].wishes[0] { plan.rounds == 0 } else { false } }())
        // The key of what it does, but no second line for the same.
        let shot = list.rows(for: "take a photo", Self.stock)
        #expect(shot[0].command == .takePhoto && shot.filter { $0.command == .takePhoto }.count == 1)
        #expect(list.rows(for: "turn on peaking", Self.stock)[0].title == "Turn on Focus Peaking")
        #expect(list.rows(for: "peaking", Self.stock)[0].wishes == [.turn(.peaking, true)] && list.rows(for: "grid lines", Self.stock)[0].wishes == [.turn(.overlays, false)])
    }

    @Test func whatNeedsPremiumSaysSoAndCanBeChosen() throws {
        var stock = Self.stock
        stock.locked = { $0 == .phoneRemote ? "Needs Premium" : nil }
        let row = try #require(list.rows(for: "phone remote", stock).first)
        #expect(row.isPossible && row.note == "Needs Premium")
    }

    @Test func saysWhyNot() {
        var stock = Self.stock
        stock.isConnected = false
        stock.choices = [:]
        stock.isPossible = { ![.series, .takePhoto].contains($0) }
        #expect(list.rows(for: "f8, iso 100", stock)[0].isPossible == false && list.rows(for: "f8, iso 100", stock)[0].note == "Needs a camera")
        #expect(list.rows(for: "focus stack", stock)[0].isPossible == false && !list.rows(for: "focus stack", stock).contains { $0.id == "set up" })
        // Of two things, the one that is possible is done all the same.
        var part = Self.stock
        part.warning = { if case .series = $0 { .init("The card is full", isRefusal: true) } else { nil } }
        let both = list.rows(for: "f8, focus stack", part)[0]
        #expect(both.isPossible && both.note?.hasPrefix("Leaves out \u{201C}Focus stack") == true && both.note?.hasSuffix("The card is full") == true && !list.rows(for: "focus stack", part)[0].isPossible)
        #expect(list.rows(for: "f8 iso 100 with extra sparkle", Self.stock).first { $0.id == "sentence" }?.note?.contains("sparkle") == true)
    }

    @Test func findsHelpAndPhotosLast() {
        let rows = list.rows(for: "how do i connect over wifi", Self.stock)
        #expect(rows.first.map { $0.isAnswer && $0.wishes == [.page("wireless#0")] } == true, "\(rows.map(\.title))")
        #expect(list.rows(for: "blue teapot", Self.stock).last?.wishes == [.find("blue teapot")])
        #expect(list.rows(for: "dark", Self.stock)[0].wishes == [.entry(BoxName("look Dark", "Dark Appearance"))])
    }

    @Test func beginsWithWhatWasDone() {
        var stock = Self.stock
        stock.recent = [.text("focus stack 20"), .command("peaking"), .entry("setup 1"), .command("no longer there")]
        let rows = list.rows(for: "", stock)
        // Two sentences are two lines.
        stock.recent = [.text("f8, iso 100"), .text("focus stack 20"), .text("f4")]
        #expect(Set(list.rows(for: "", stock).map(\.id)).count == list.rows(for: "", stock).count && list.rows(for: "", stock).prefix(3).map(\.title) == ["Aperture f/8, ISO 100", "Focus stack, 20 photos, near to far, small steps", "Aperture f/4"])
        for text in ["f", "s", "raw", "focus", "photo", "grid", "wifi", "timelapse", "f8, focus stack"] {
            let ids = list.rows(for: text, Self.stock).map(\.id)
            #expect(Set(ids).count == ids.count, "\(text): \(ids)")
        }
        #expect(rows.filter { $0.group == .recent }.map(\.title) == ["Focus stack, 20 photos, near to far, small steps", "Turn on Focus Peaking", "Portrait"])
        #expect(rows.contains { $0.group == .examples })
        // Every example is understood.
        for place in KeyPlace.allCases {
            for isConnected in [true, false] {
                var stock = Self.stock
                (stock.place, stock.isConnected) = (place, isConnected)
                for row in list.rows(for: "", stock) {
                    guard case .type(let text)? = row.wishes.first else { continue }
                    let first = list.rows(for: text, Self.stock).first
                    #expect(first.map { !["find"].contains($0.id) && !$0.id.hasPrefix("page") } == true, "\(text): \(first?.title ?? "nothing")")
                }
            }
        }
    }

    /// It is asked with every letter.
    @Test func isFastEnoughToType() {
        let stock = Self.stock, texts = ["f", "focus stack, front to back", "f8, ISO 100, hide the grid and stack 20 photos front to back", "how do i connect", "blue teapot, red cup, green plate and a yellow spoon"]
        // The manual is prepared once, when the app starts.
        _ = list.rows(for: "how do I start", stock)
        for text in texts {
            let time = ContinuousClock().measure { _ = list.rows(for: text, stock) }
            #expect(time < .milliseconds(400), "\(text): \(time)")
            print("TIME \(text): \(time)")
        }
    }
}

/// With everything that the app adds to the list.
@Suite struct BoxCatalogTests {
    static var stock: BoxStock {
        var stock = BoxListTests.stock
        stock.choices[.quality] = ["RAW", "cRAW", "RAW + Large Fine", "cRAW + Large Fine", "Large Fine JPEG", "Small Fine JPEG"].map { SettingValue($0) }
        stock.choices[.focusMode] = ["One Shot", "Servo", "Manual"].map { SettingValue($0) }
        stock.choices[.silentShutter] = ["Off", "On"].map { SettingValue($0) }
        stock.choices[.metering] = ["Evaluative", "Partial", "Spot", "Center-Weighted Average"].map { SettingValue($0) }
        stock.entries = BoxCatalog.all.map { $0.entry(isOn: $0.isSwitch ? $0.id != "jpeg only" : nil, now: ["battery": "82%"][$0.id]) } + BoxCatalog.panes.map(\.entry) + ["Auto", "Light", "Dark", "Black"].map(BoxCatalog.appearance)
        stock.entries += ["Thirds", "Golden Ratio", "Golden Spiral", "Center"].map(BoxCatalog.grid) + ["Waveform", "Parade", "Vectorscope", "Zones"].map { BoxCatalog.scope($0, "waveform") }
        stock.entries += [BoxCatalog.setup("1", "Food"), BoxCatalog.shoot("a", "Smith wedding"), BoxCatalog.set("Red shoes")]
        return stock
    }

    private let list = BoxList()

    private func first(_ text: String) -> BoxRow? { list.rows(for: text, Self.stock).first }

    /// What photographers say, and the first line of the list for it.
    @Test(arguments: [
        ("shoot raw", "File format RAW"), ("RAW+JPEG", "File format RAW + Large Fine"), ("raw and jpeg", "File format RAW + Large Fine"), ("jpeg only", "File format Large Fine JPEG"), ("burst mode", "Drive High-Speed Continuous"), ("burst off", "Drive Single"),
        ("manual focus", "Focus mode Manual"), ("back to autofocus", "Focus mode One Shot"), ("eye af", "Focus area Face + Tracking"), ("silent shutter off", "Silent shutter Off"), ("spot metering", "Metering Spot"),
        ("overexposed by a stop", "1 stop darker"), ("5600", "Kelvin 5600"), ("-0.7", "Compensation -0.7"), ("set everything to auto", "Set Exposure to Auto"),
        ("stack 30 images from front to back", "Focus stack, 30 photos, near to far, small steps"), ("wait 5 seconds and take a photo", "1 photo, starts in 5 seconds"), ("burst of 10", "Take 10 photos"),
        ("red peaking", "Red Focus Peaking"), ("zebra at 95%", "Highlight Warning Limit 95%"), ("move histogram to the top left", "Histogram at the Top Left"), ("rgb parade", "Parade"), ("rule of thirds", "Thirds"), ("golden ratio", "Golden Ratio"),
        ("square crop", "Crop Lines 1:1"), ("crop 4x5", "Crop Lines 4:5"), ("no crop", "No Crop Lines"), ("overlay opacity 50%", "Overlay Opacity 50%"), ("mirror the live view", "Mirror"), ("rotate live view", "Rotate Right"),
        ("dark mode", "Dark Appearance"), ("make the background gray", "Middle Gray around the Picture"), ("clean view", "Hide Everything over the Picture"), ("simple mode", "Turn off All Controls"),
        ("go to set red shoes", "Go to Set \u{201C}Red shoes\u{201D}"), ("go to set Blue vase", "New set \u{201C}Blue vase\u{201D}"), ("open shoot smith wedding", "Open Shoot \u{201C}Smith wedding\u{201D}"), ("go back to the smith shoot", "Open Shoot \u{201C}Smith wedding\u{201D}"), ("food setup", "Food"), ("save setup as Table", "Save setup \u{201C}Table\u{201D}"),
        ("photos over iso 800", "Find photos: iso>800"), ("4 star raws", "Find photos: stars:4 type:raw"), ("find red dress with 4 stars", "Find photos: red dress stars:4"), ("sort by rating", "Most Stars First"), ("select all", "Select All Photos"),
        ("email this photo", "Export by Mail"), ("export picks as jpeg", "Export as Full-Size JPEG"), ("import from card", "Import Photos"), ("backup", "Second Copy on Another Drive\u{2026}"), ("only copy jpeg", "Turn on Copy Only the JPEG"), ("don't show new photos large", "Turn off Show New Photos Large"),
        ("how much battery is left", "Battery: 82%"), ("preferences", "Settings\u{2026}"), ("lightroom settings", "Lightroom Settings"), ("quit", "Quit Clickstop"), ("stop showing new photos", "Turn off Show New Photos Large"),
    ])
    func understands(_ text: String, _ title: String) {
        let rows = list.rows(for: text, Self.stock)
        #expect(rows.first?.title == title && rows.first?.isPossible == true && rows.first?.group == .found, "\(rows.prefix(3).map(\.title))")
    }

    @Test(arguments: [
        ("switch to raw and turn on peaking", "File format RAW, turn on Focus Peaking"), ("hide grid, histogram off, dark mode", "Turn off Grid Lines, turn off Histogram, Dark Appearance"), ("grid and histogram off", "Turn off Grid Lines, turn off Histogram"),
        ("turn on peaking and histogram", "Turn on Focus Peaking, turn on Histogram"), ("manual mode f8 1/125 iso 100 daylight raw", "Mode M, Aperture f/8, Shutter 1/125, ISO 100, white balance Daylight, file format RAW"),
        ("burst off, manual focus and zebra 90%", "Drive Single, focus mode Manual, Highlight Warning Limit 90%"),
    ])
    func joinsAnything(_ text: String, _ title: String) { #expect(first(text)?.title == title) }

    /// Nothing may take a photo or start a series that was called off.
    @Test(arguments: ["don't take a photo", "do not shoot", "don't start a timelapse", "never take a photo", "cancel the timelapse", "stop the timelapse", "stop focus stacking", "stop taking photos", "stop bracketing", "end series"])
    func startsNothingThatIsCalledOff(_ text: String) {
        let rows = list.rows(for: text, Self.stock)
        #expect(rows.first.map { $0.wishes == [.orders([.halt])] || $0.group == .guesses } == true, "\(rows.prefix(2))")
        #expect(rows.allSatisfy { $0.group == .guesses || !$0.wishes.contains(where: \.takesPhotos) }, "\(rows.prefix(3).map(\.title))")
    }

    /// What works is done, and what does not is named before.
    @Test(arguments: [
        ("f8 and dim the lights", "Aperture f/8", "Leaves out \u{201C}dim the lights\u{201D}"),
        ("make me a coffee, order pizza and f8", "Aperture f/8", "Leaves out \u{201C}make me a coffee\u{201D}, \u{201C}order pizza\u{201D}"),
        ("take 3 photos and upload them to dropbox", "Take 3 photos", "Leaves out \u{201C}upload them to dropbox\u{201D}"),
        ("f8, flash to half and take a photo", "Aperture f/8", "Leaves out \u{201C}flash to half\u{201D}, so no photo is taken"),
        ("focus stack 20 photos with extra sparkle", "Set up: Focus stack, 20 photos, near to far, small steps", "Leaves out \u{201C}with extra sparkle\u{201D}, so it is only set up, and you start it"),
        ("f8 but don't take a photo", "Aperture f/8", nil), ("don't take a photo but set f8", "Aperture f/8", nil),
        ("new shoot called Autumn, f8 and make tea", "New shoot \u{201C}Autumn\u{201D}, aperture f/8", "Leaves out \u{201C}make tea\u{201D}"),
    ] as [(String, String, String?)])
    func doesThePartThatWorks(_ text: String, _ title: String, _ note: String?) {
        let row = first(text)
        #expect(row?.title == title && row?.note == note && row?.isPossible == true, "\(row?.title ?? "-"), \(row?.note ?? "-")")
    }

    /// A photo that would be another one without the missing part is not taken.
    @Test(arguments: ["take a photo with flash", "f8, flash to half and take a photo", "take a photo and use the big flash", "focus stack 20 with the red filter", "bracket 5 photos in black and white", "a photo every 10 seconds until sunset", "don't take a photo, f8", "cancel the timelapse and take a photo", "f8, don't start the timelapse", "dim the lights and shoot"])
    func takesNoOtherPhoto(_ text: String) {
        let rows = list.rows(for: text, Self.stock)
        #expect(rows.allSatisfy { $0.group == .guesses || !$0.wishes.contains(where: \.takesPhotos) }, "\(rows.prefix(3).map(\.title))")
    }

    @Test func answersFromTheManual() {
        let black = list.rows(for: "why is my live view black", Self.stock)
        #expect(black[0].isAnswer && black[0].title == "The live view is black" && black[0].wishes == [.page("trouble-camera#13")])
        // The part that is a question is answered below what is done.
        let both = list.rows(for: "f8 and why is my live view black", Self.stock)
        #expect(both[0].wishes == [.orders([.change(.aperture, "8")])] && both[1].isAnswer && both[1].group == .leftOut)
        #expect(list.rows(for: "how do I order a pizza", Self.stock)[0].id == "no answer")
        // A question never does something with the Return key, unless it is one that the app answers itself.
        for text in ["how do I take a photo", "how do I crop a photo", "can I start a timelapse", "why does it not shoot"] { #expect(list.rows(for: text, Self.stock)[0].wishes.allSatisfy { if case .page = $0 { true } else { false } }, "\(text)") }
    }

    @Test func guessesWithoutChoosing() {
        let rows = list.rows(for: "lock the focus", Self.stock)
        #expect(rows.first?.group == .guesses && rows.last?.wishes == [.find("lock the focus")], "\(rows.map(\.title))")
    }

    @Test func listsEverything() {
        let rows = list.rows(for: "?", Self.stock)
        #expect(Set(rows.map(\.id)).count == rows.count)
        for command in KeyCommand.allCases where !CommandName.leftOut.contains(command) && CommandName.settings[command] == nil { #expect(rows.contains { $0.command == command }, "\(command)") }
        for entry in Self.stock.entries { #expect(rows.contains { $0.id == "entry \(entry.id)" }, "\(entry.id)") }
        for (_, texts) in BoxList.sayings {
            for text in texts { #expect(first(text)?.isSentence == true && first(text)?.note == nil, "\(text): \(first(text)?.title ?? "")") }
        }
        let crops = list.rows(for: "? crop", Self.stock)
        #expect(crops.count > 8 && crops.count < rows.count / 4)
    }

    /// Its own name finds each of them, and no phrase of one stands for another, too.
    @Test func everyNameFindsItsEntry() {
        let stock = Self.stock
        for entry in stock.entries {
            let rows = list.rows(for: entry.title, stock)
            #expect(rows.prefix(2).contains { $0.id == "entry \(entry.id)" || $0.wishes.first?.entry == entry.name }, "\(entry.title): \(rows.prefix(3).map(\.title))")
        }
        var owners: [String: Set<String>] = [:]
        for entry in stock.entries { for text in entry.says { owners[text, default: []].insert(entry.id) } }
        for (command, says) in Phrases.commands { for text in says where owners[Lexicon.key(text)] != nil { owners[Lexicon.key(text)]?.insert("\(command)") } }
        // The number tells these apart: "zebra" is on or off, and "zebra 90%" is the limit.
        let numbers = Set(stock.entries.filter { $0.percent != nil }.map(\.id)), shared = owners.filter { $0.value.count > 1 && $0.value.isDisjoint(with: numbers) }
        #expect(shared.isEmpty, "\(shared)")
    }

    @Test func repeatsTheLast() {
        var stock = Self.stock
        stock.recent = [.text("f8, iso 100"), .command("peaking")]
        #expect(list.rows(for: "again", stock).map(\.title) == ["Aperture f/8, ISO 100"])
    }

    @Test func readsDays() {
        let day = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12)) ?? .now
        #expect(FindWords.read("photos from yesterday", today: day) == "date:2026.12.25")
        #expect(FindWords.read("photos from last month", today: day) == "date:2026.11")
        #expect(FindWords.read("4 star photos from the last 7 days", today: day)?.contains("date>=2026.12.20") == true)
        #expect(FindWords.read("photos from this week", today: day)?.hasPrefix("date>=2026.12.2") == true)
        #expect(FindWords.read("raws from last week", today: day)?.contains("date<=2026.12.") == true)
    }

    static var photoStock: BoxStock {
        var stock = Self.stock
        stock.place = .photo
        return stock
    }

    /// On an open photo, light and color are that photo's.
    @Test(arguments: [
        ("a stop brighter", "Photo 1 stop brighter"), ("make it brighter", "Photo \u{2153} stop brighter"), ("much darker", "Photo 1 stop darker"), ("two thirds of a stop darker", "Photo \u{2154} stop darker"), ("darken by 1 1/3 stops", "Photo 1\u{2153} stops darker"), ("brighter by half a stop", "Photo 0.50 stop brighter"),
        ("exposure +0.7", "Photo exposure +0.70"), ("+0.7", "Photo exposure +0.70"), ("exposure -1 1/3", "Photo exposure \u{2212}1.33"), ("exposure up 1 stop", "Photo 1 stop brighter"), ("it's too dark", "Photo \u{2154} stop brighter"), ("lighten the photo a bit", "Photo \u{2153} stop brighter"),
        ("5600", "Photo temperature 5600 K"), ("5,600 K", "Photo temperature 5600 K"), ("temp 4800", "Photo temperature 4800 K"), ("white balance 3200 kelvin", "Photo temperature 3200 K"), ("300 K warmer", "Photo 300 K warmer"),
        ("warmer", "Photo warmer"), ("a bit cooler", "Photo a bit cooler"), ("much warmer", "Photo much warmer"), ("too yellow", "Photo cooler"), ("tint +10", "Photo tint +10"), ("tint -5", "Photo tint \u{2212}5"), ("more magenta", "Photo more magenta"), ("less green", "Photo more magenta"), ("too green", "Photo more magenta"), ("a bit greener", "Photo greener"),
        ("crop to 4x5", "Crop photo to 4:5"), ("crop 16:9", "Crop photo to 16:9"), ("4 by 5 crop", "Crop photo to 4:5"), ("square crop", "Crop photo to 1:1"), ("remove the crop", "Remove photo\u{2019}s crop"), ("crop", "Crop Photo"),
        ("reset exposure", "Reset photo\u{2019}s exposure"), ("reset white balance", "Reset photo\u{2019}s white balance"), ("as shot", "Reset photo\u{2019}s white balance"), ("remove all adjustments", "Reset photo to how it was taken"), ("reset", "Reset photo to how it was taken"),
        ("a stop brighter, 5600 kelvin and tint +4", "Photo 1 stop brighter, photo temperature 5600 K, photo tint +4"), ("warmer and next photo", "Photo warmer, next photo"), ("apply to all photos", "Give All Photos the Same Look"), ("f8", "Aperture f/8"),
    ])
    func adjustsThePhotoOnScreen(_ text: String, _ title: String) {
        let rows = list.rows(for: text, Self.photoStock)
        #expect(rows.first?.title == title, "\(rows.prefix(3).map(\.title))")
    }

    @Test func knowsPhotoFromCamera() {
        let both = list.rows(for: "a stop brighter", Self.photoStock).prefix(2).map(\.title)
        #expect(both == ["Photo 1 stop brighter", "On the camera: 1 stop brighter"])
        // Before the shot it is the camera, unless a photo is named.
        #expect(first("a stop brighter")?.title == "1 stop brighter" && first("5600")?.title == "Kelvin 5600" && first("square crop")?.title == "Crop Lines 1:1")
        let named = first("make the photo a stop brighter")
        #expect(named?.title == "Photo 1 stop brighter" && named?.isPossible == false && named?.note == "Open a photo first")
        #expect(first("crop lines 4:5")?.title == "Crop Lines 4:5" && list.rows(for: "crop lines 4:5", Self.photoStock).first?.title == "Crop Lines 4:5")
        for text in BoxList.photoSayings.flatMap(\.texts) {
            let row = list.rows(for: text, Self.photoStock).first
            #expect(row?.isSentence == true && row?.note == nil, "\(text): \(row?.title ?? "")")
        }
        #expect(PhotoWords.read("don't make it brighter", isOnShow: true) == nil && PhotoWords.read("brighter sparkle", isOnShow: true) == nil && PhotoWords.read("photos", isOnShow: true) == nil)
    }
}
