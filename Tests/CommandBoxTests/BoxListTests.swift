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
        ("remote", .phoneRemote), ("wifi", .wireless), ("wi-fi", .wireless), ("export", .copyToFolder), ("lightroom", .sendToLightroom), ("hotkeys", .help), ("tutorial", .tour), ("sd card", .importPhotos),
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
        #expect(both.isPossible && both.note == "The card is full" && !list.rows(for: "focus stack", part)[0].isPossible)
        #expect(list.rows(for: "f8 iso 100 with extra sparkle", Self.stock).first { $0.id == "sentence" }?.note?.contains("sparkle") == true)
    }

    @Test func findsHelpAndPhotosLast() {
        let rows = list.rows(for: "how do i connect over wifi", Self.stock)
        #expect(rows.contains { $0.wishes == [.page("wireless")] }, "\(rows.map(\.title))")
        #expect(list.rows(for: "blue teapot", Self.stock).last?.wishes == [.find("blue teapot")])
        #expect(list.rows(for: "dark", Self.stock)[0].wishes == [.entry("look Dark")])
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
        for text in texts {
            let time = ContinuousClock().measure { _ = list.rows(for: text, stock) }
            #expect(time < .milliseconds(400), "\(text): \(time)")
            print("TIME \(text): \(time)")
        }
    }
}
