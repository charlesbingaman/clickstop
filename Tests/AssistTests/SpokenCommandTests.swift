import Cameras
import Testing
@testable import Assist

@Suite struct SpokenCommandTests {
    @Test func understandsSeveralInOneBreath() {
        #expect(SpokenCommand.read("Next set, two stops down, mark that one.") == [.nextSet(nil), .stops(nil, -2), .act(.flag(.pick))])
        #expect(SpokenCommand.read("please shoot and then go to the next photo") == [.shoot, .act(.next)])
    }

    /// What is said, the dial, and the stops.
    private static let stops: [String: (CameraSetting?, Double)] = [
        "Two stops down": (nil, -2), "to stops down": (nil, -2), "2 stops darker": (nil, -2), "one stop up": (nil, 1), "up a stop": (nil, 1),
        "a third of a stop brighter": (nil, 0.333), "two thirds of a stop down": (nil, -0.667), "half a stop up": (nil, 0.5), "1/3 stop up": (nil, 0.333),
        "one and a half stops down": (nil, -1.5), "one and a third stops up": (nil, 1.333), "aperture one stop down": (.aperture, -1), "one stop faster": (.shutterSpeed, -1),
        "ISO two stops up": (.iso, 2), "open up one stop": (.aperture, 1), "stop down half a stop": (.aperture, -0.5), "stop down": (.aperture, -1),
        "a 3rd of a stop up": (nil, 0.333), "A 3rd of a stock up.": (nil, 0.333), "2 3rds of a stop down": (nil, -0.667),
        "a 3rd of a stopup": (nil, 0.333),
    ]

    @Test(arguments: stops.keys.sorted()) func understandsStops(_ text: String) {
        let (wanted, amount) = Self.stops[text]!
        guard case .stops(let setting, let stops)? = SpokenCommand.read(text)?.first else {
            Issue.record("\(text): \(String(describing: SpokenCommand.read(text)))")
            return
        }
        #expect(setting == wanted && abs(stops - amount) < 0.001, "\(text): \(stops)")
    }

    /// What is said, the dial, and what would be typed into it.
    private static let values: [String: (CameraSetting, String)] = [
        "f 5.6": (.aperture, "5.6"), "F8": (.aperture, "8"), "f/2.8": (.aperture, "2.8"), "aperture five point six": (.aperture, "5.6"), "f eleven": (.aperture, "11"), "f-stop eight": (.aperture, "8"),
        "F H.": (.aperture, "8"), "ISO 400": (.iso, "400"), "ISO four hundred": (.iso, "400"), "ISO sixteen hundred": (.iso, "1600"), "iso 1,600": (.iso, "1600"), "ISO to one hundred": (.iso, "100"),
        "ISO two thousand five hundred": (.iso, "2500"), "ISO auto": (.iso, "Auto"), "shutter 1/250": (.shutterSpeed, "1/250"), "shutter one two-fiftieth": (.shutterSpeed, "1/250"),
        "one sixtieth": (.shutterSpeed, "1/60"), "1/200th of a second": (.shutterSpeed, "1/200"), "1 125th": (.shutterSpeed, "1/125"), "shutter speed one twenty-five": (.shutterSpeed, "125"),
        "one over two hundred": (.shutterSpeed, "1/200"), "shutter two seconds": (.shutterSpeed, "2s"), "5600 kelvin": (.kelvin, "5600"), "fifty-six hundred kelvin": (.kelvin, "5600"),
        "kelvin five thousand": (.kelvin, "5000"), "white balance daylight": (.whiteBalance, "Daylight"), "compensation minus one": (.exposureCompensation, "-1"), "exposure compensation plus 0.7": (.exposureCompensation, "0.7"),
    ]

    @Test(arguments: values.keys.sorted()) func understandsValues(_ text: String) {
        let (setting, value) = Self.values[text]!
        #expect(SpokenCommand.read(text) == [.change(setting, value)], "\(text): \(String(describing: SpokenCommand.read(text)))")
    }

    @Test func understandsMarksAndSets() {
        #expect(SpokenCommand.read("four stars") == [.act(.stars(4))])
        #expect(SpokenCommand.read("give it 5 stars") == [.act(.stars(5))])
        #expect(SpokenCommand.read("red") == [.act(.color(.red))])
        #expect(SpokenCommand.read("next set called blue cups") == [.nextSet("Blue cups")])
        #expect(SpokenCommand.read("New set") == [.nextSet(nil)])
        #expect(SpokenCommand.read("use this as the reference") == [.makeReference])
        #expect(SpokenCommand.read("Undo that") == [.undo])
        #expect(SpokenCommand.read("stop listening") == [.stopListening])
    }

    /// Said as one would say it to an assistant.
    private static let natural: [String: [SpokenCommand]] = [
        "get a little more light in here": [.stops(nil, 1.0 / 3)], "I need some more light on this": [.stops(nil, 1.0 / 3)], "the picture is way too dark for me": [.stops(nil, 2.0 / 3)],
        "can we go two stops darker on this one": [.stops(nil, -2)], "give it another third of a stop of light": [.stops(nil, 1.0 / 3)], "blur the background a bit more": [.stops(.aperture, 1)],
        "I want everything from front to back in focus": [.stops(.aperture, -1)], "freeze the splash": [.stops(.shutterSpeed, -1)], "that's too noisy, bring the sensitivity down": [.stops(.iso, -1)],
        "it looks a bit cold": [.warmth(200)], "the skin looks too orange": [.warmth(-400)], "alright let's grab three quick ones": [.shoot, .shoot, .shoot], "get me another picture of that": [.shoot],
        "a bit more light and then grab one": [.stops(nil, 1.0 / 3), .shoot], "let's go with f four on the lens and grab a shot": [.change(.aperture, "4"), .shoot],
        "put the lens at five six and the ISO at two hundred, then shoot": [.change(.aperture, "5.6"), .change(.iso, "200"), .shoot], "I need a two fiftieth and ISO 100 for the flash": [.change(.shutterSpeed, "1/250"), .change(.iso, "100")],
        "let's bring it down to f eight and bump the ISO up to eight hundred": [.change(.aperture, "8"), .change(.iso, "800")], "switch to daylight and drop the ISO to one hundred": [.change(.whiteBalance, "Daylight"), .change(.iso, "100")],
        "use tungsten light settings": [.change(.whiteBalance, "Tungsten")], "double the ISO": [.stops(.iso, 1)], "can you take three more": [.shoot, .shoot, .shoot], "a stop darker please, then take two": [.stops(nil, -1), .shoot, .shoot],
        // What is wrong, and then what to do about it: only that counts.
        "too dark, ISO 800": [.change(.iso, "800")], "that's a bit too bright, close down half a stop": [.stops(.aperture, -0.5)],
        "put these two next to each other": [.act(.compare)], "compare these and then look closer": [.act(.compare), .act(.zoom)], "bring back the whole picture": [.leave(.zoom)], "let's see the live picture again": [.showLiveView],
        "that was great, mark it green and go to the next one": [.act(.color(.green)), .act(.next)], "give this one the full five stars": [.act(.stars(5))], "reject this one and take another": [.act(.flag(.reject)), .shoot],
        "show me the one I just took": [.latest], "is there a hair on the plate": [.findFlaws], "on to the next dish": [.nextSet(nil)], "new setup called red velvet": [.nextSet("Red velvet")],
        "this is how the set should look from now on": [.makeReference], "oh put that back the way it was": [.undo], "undo that and go back to ISO 100": [.undo, .change(.iso, "100")],
        // Heard wrongly, and still clear.
        "for some hair.": [.act(.compare)], "is there some hair on it": [.findFlaws], "next step": [.nextSet(nil)], "f2.a dizo 400": [.change(.aperture, "2.8"), .change(.iso, "400")],
    ]

    @Test(arguments: natural.keys.sorted()) func understandsNaturalSentences(_ text: String) {
        let order = SpokenCommand.order(text)
        #expect(order.isWhole && order.commands == Self.natural[text]!, "\(text): \(order)")
    }

    /// Talk on a set, even right after the name.
    @Test(arguments: ["is really heavy today", "can someone get me a coffee", "needs a new battery soon", "bag is in the other room", "what time is lunch", "could you move a little to the left", "smile for me", "I like how the sauce runs down there",
                      "look at the camera and smile", "is that too much salt on the plate", "it's too hot in this room", "let's take a break", "take two steps back", "grab the reflector please", "grab me a coffee", "get some water", "put it back on the table",
                      "the light is too bright in my eyes", "freeze right there", "hold that pose", "throw it out the window", "one second", "the blue one is prettier", "can you give it a little more salt", "get the red plate", "a bit more to the left",
                      "open the window", "close the door", "some more sauce here"]) func ignoresTalkAfterTheName(_ text: String) {
        let order = SpokenCommand.order(text)
        #expect(!order.isWorthDoing, "\(text): \(order)")
    }

    /// What is said after the name, and what comes of it. The first ones are what the Mac writes for the same sentence.
    private static let sentences: [String: [SpokenCommand]] = {
        let three: [SpokenCommand] = [.change(.aperture, "2.8"), .change(.iso, "400"), .change(.shutterSpeed, "1/100")]
        return [
            "f2.8 iso400 1/100th of a second": three, "F 2.8 ISO 400 100th of a second.": three, "F2.8, ISO 400, 1/100 of a second.": three, "f two eight ISO four hundred one one hundredth": three,
            "F 2.8 ISO 401 100th of a second": three, "F2.8 ISO 4001/100 of a second": three, "2.8, 400, 1/100": three, "set the aperture to f2.8, the ISO to 400 and the shutter to one hundredth": three,
            "aperture two point eight, ISO four hundred, shutter speed a hundredth of a second": three,
            "f8 at a hundred and twenty fifth": [.change(.aperture, "8"), .change(.shutterSpeed, "1/125")], "ISO four hundred and one hundredth of a second": [.change(.iso, "400"), .change(.shutterSpeed, "1/100")],
            "two hundredth of a second": [.change(.shutterSpeed, "1/200")], "a two-fiftieth": [.change(.shutterSpeed, "1/250")], "one over a hundred": [.change(.shutterSpeed, "1/100")], "a second and a half": [.change(.shutterSpeed, "1.5s")],
            "400 ISO": [.change(.iso, "400")], "raise the ISO to 800": [.change(.iso, "800")], "open up to two eight and take the shot": [.change(.aperture, "2.8"), .shoot], "f 28": [.change(.aperture, "2.8")], "two point eight": [.change(.aperture, "2.8")],
            "take a photo at f8 and ISO 200": [.change(.aperture, "8"), .change(.iso, "200"), .shoot], "f8, take a photo, then f11, take a photo": [.change(.aperture, "8"), .shoot, .change(.aperture, "11"), .shoot],
            "take three photos": [.shoot, .shoot, .shoot], "photo": [.shoot], "could you please take a photo": [.shoot], "go back one and check it for dust": [.act(.previous), .findFlaws],
            "manual mode, f/11, 1/200 and ISO 100": [.change(.mode, "M"), .change(.aperture, "11"), .change(.shutterSpeed, "1/200"), .change(.iso, "100")],
            "f 2.8, no, f 4": [.change(.aperture, "4")], "f 2.8, I mean f 4": [.change(.aperture, "4")], "take a photo, no, stop": [.halt],
            "next set, lipstick, f 5.6": [.nextSet("Lipstick"), .change(.aperture, "5.6")], "start a new set called red shoes and take a photo": [.nextSet("Red shoes"), .shoot], "new set called coffee and cake": [.nextSet("Coffee and cake")],
            "make it a stop brighter": [.stops(nil, 1)], "bring it down a stop": [.stops(nil, -1)], "one more stop of light": [.stops(nil, 1)], "raise the ISO by a stop": [.stops(.iso, 1)], "a faster shutter speed": [.stops(.shutterSpeed, -1)],
            "wide open": [.stops(.aperture, 20)], "it's too dark": [.stops(nil, 2.0 / 3)], "white balance to daylight": [.change(.whiteBalance, "Daylight")], "set the white balance to 5600": [.change(.kelvin, "5600")], "5600k": [.change(.kelvin, "5600")],
            "a bit warmer": [.warmth(200)], "set ISO to auto": [.change(.iso, "Auto")], "zoom in and check the focus": [.act(.zoom)], "stop comparing": [.leave(.compare)], "please just stop": [.halt], "never mind": [.halt],
        ]
    }()

    @Test(arguments: sentences.keys.sorted()) func understandsWholeSentences(_ text: String) {
        #expect(SpokenCommand.read(text, isAddressed: true) == Self.sentences[text]!, "\(SpokenCommand.order(text))")
    }

    /// How macOS 27 wrote down spoken sentences: 60 of them, in five voices. It turns "one one-hundredth" into "1100".
    private static let written: [String: [SpokenCommand]] = {
        let three: [SpokenCommand] = [.change(.aperture, "2.8"), .change(.iso, "400"), .change(.shutterSpeed, "1/100")]
        return [
            "F 2.8, ISO 400, 1100 of a second.": three,
            "F2.8, ISO 400, one 100th of a second.": three,
            "F 2.8, ISO 400, one 100 of a second.": three,
            "F2.8 ISO 40100th of a second.": three,
            "F 2.8 iso 40100s of a second.": three,
            "F 2.8. ISO 400100th of a second.": three,
            "F28, ISO 400, 100th of a second.": three,
            "F2H, ISO 400, 100th of a second.": three,
            "F28, ISO 400, 100s of a second.": three,
            "2.8, 400, one over 100.": three,
            "set the aperture to 2.8, the ISO to 400 and the shutter to 1100.": [.change(.aperture, "2.8"), .change(.iso, "400"), .change(.shutterSpeed, "100")],
            "F8 at 1125, ISO 100.": [.change(.aperture, "8"), .change(.shutterSpeed, "125"), .change(.iso, "100")],
            "FH at 1125th, ISO 100.": [.change(.aperture, "8"), .change(.shutterSpeed, "1/125"), .change(.iso, "100")],
            "F8, 1200, ISO 100 and take a photo.": [.change(.aperture, "8"), .change(.shutterSpeed, "200"), .change(.iso, "100"), .shoot],
            "FAs, 1200, ISO 100 and take a photo.": [.change(.aperture, "8"), .change(.shutterSpeed, "200"), .change(.iso, "100"), .shoot],
            "F5.6, 1 to 50th, ISO 800.": [.change(.aperture, "5.6"), .change(.shutterSpeed, "1/250"), .change(.iso, "800")],
            "F5.6, 1250th, ISO 800.": [.change(.aperture, "5.6"), .change(.shutterSpeed, "1/250"), .change(.iso, "800")],
            "at 5.61250 is ISO 800.": [.change(.aperture, "5.6"), .change(.shutterSpeed, "1/250"), .change(.iso, "800")],
            "F5.6, 1250, ISO 800.": [.change(.aperture, "5.6"), .change(.shutterSpeed, "250"), .change(.iso, "800")],
            "F4, 160th, ISO 1600.": [.change(.aperture, "4"), .change(.shutterSpeed, "1/60"), .change(.iso, "1600")],
            "F1.4, 18000th, ISO 100.": [.change(.aperture, "1.4"), .change(.shutterSpeed, "1/8000"), .change(.iso, "100")],
            "F 11, 1160th, ISO 200, then take 3 photos.": [.change(.aperture, "11"), .change(.shutterSpeed, "1/160"), .change(.iso, "200"), .shoot, .shoot, .shoot],
            "manual modes, F 16, 1200, ISO 100.": [.change(.mode, "M"), .change(.aperture, "16"), .change(.shutterSpeed, "200"), .change(.iso, "100")],
            "ISO 12,800.": [.change(.iso, "12800")],
            "raised the ISO to 800.": [.change(.iso, "800")],
            "open up to 28, bump the ISO to 800 and take the shot.": [.change(.aperture, "2.8"), .change(.iso, "800"), .shoot],
            "open up to 2 8, bump the ISO to 800 and take the shot.": [.change(.aperture, "2.8"), .change(.iso, "800"), .shoot],
            "make it a stop writer.": [.stops(nil, 1)],
            "make it a stop rider.": [.stops(nil, 1)],
            "make it a stopbridger.": [.stops(nil, 1)],
            "half a stop up, and a big warmer.": [.stops(nil, 0.5), .warmth(200)],
            "half a stopup, and a bit warmer.": [.stops(nil, 0.5), .warmth(200)],
            "half a stock up and a bit warmer.": [.stops(nil, 0.5), .warmth(200)],
            "shutter speed 1500th.": [.change(.shutterSpeed, "1/500")],
            "shutter speed 1500.": [.change(.shutterSpeed, "500")],
            "shutter 11000th, aperture 4.": [.change(.shutterSpeed, "1/1000"), .change(.aperture, "4")],
            "half a 2nd at F16.": [.change(.shutterSpeed, "1/2"), .change(.aperture, "16")],
            "ISOAuto.": [.change(.iso, "Auto")],
            "isolato.": [.change(.iso, "Auto")],
            "aperture priority, F2.8, exposure compensation +one.": [.change(.mode, "Av"), .change(.aperture, "2.8"), .change(.exposureCompensation, "1")],
            "wide balance 5600 Kelvin.": [.change(.kelvin, "5600")],
            "why balance 5,600 Kelvin?": [.change(.kelvin, "5600")],
            "wide balanced, daylight, NISO 200.": [.change(.whiteBalance, "Daylight"), .change(.iso, "200")],
            "marked the one and go to the next.": [.act(.flag(.pick)), .act(.next)],
            "go back to one and check it for dust.": [.act(.previous), .findFlaws],
            "ISO 320, F3.2,1320.": [.change(.iso, "320"), .change(.aperture, "3.2"), .change(.shutterSpeed, "320")],
            "one 50th.": [.change(.shutterSpeed, "1/50")],
            "150th.": [.change(.shutterSpeed, "1/50")],
            "shutter one slash 100.": [.change(.shutterSpeed, "1/100")],
            "F 9, F 7.one, F6.3.": [.change(.aperture, "6.3")],
            "bring the exposure down a 3rd and take another one.": [.stops(nil, -1.0 / 3), .shoot],
        ]
    }()

    @Test(arguments: written.keys.sorted()) func understandsWhatTheMacWrites(_ text: String) {
        #expect(SpokenCommand.read(text, isAddressed: true) == Self.written[text]!, "\(SpokenCommand.order(text))")
    }

    /// One part is not clear, and the rest is done. But a sentence that only contains a command is talk.
    @Test func doesWhatIsClear() {
        let order = SpokenCommand.order("f8, ISO banana, 1/100")
        #expect(order.isWorthDoing && order.commands == [.change(.aperture, "8"), .change(.shutterSpeed, "1/100")] && order.unclear == ["iso banana"])
        #expect(SpokenCommand.order("f2.8 and don't take a photo").commands == [.change(.aperture, "2.8")])
        for talk in ["don't shoot", "don't shoot yet", "take a photo when I say so", "is over there next to the door", "bag is in the car", "focus is off", "shoot me an email", "one more stop", "move the light up a bit",
                     "turn the light down a stop", "the shutter is broken", "what is the time", "next set is where the lamp goes over there", "next set, guys, come here"] {
            #expect(!SpokenCommand.order(talk).isWorthDoing, "\(talk)")
        }
    }

    @Test func namesASetWithoutCalled() {
        #expect(SpokenCommand.read("Next set, lipstick.", isAddressed: true) == [.nextSet("Lipstick")])
        #expect(SpokenCommand.read("new set blue cups", isAddressed: true) == [.nextSet("Blue cups")])
        #expect(SpokenCommand.read("Next set, 2 stops down. Mark the one.", isAddressed: true) == [.nextSet(nil), .stops(nil, -2), .act(.flag(.pick))])
        #expect(SpokenCommand.read("next set please", isAddressed: true) == [.nextSet(nil)])
        for text in ["next set mark", "next set two stops", "next set is where the lamp goes over there", "next set everyone"] { #expect(SpokenCommand.read(text, isAddressed: true) == nil, "\(text)") }
        #expect(SpokenCommand.read("Next set, lipstick.") == nil)
    }

    @Test func everyExampleWorks() {
        for phrase in SpokenCommand.examples.flatMap(\.phrases) { #expect(SpokenCommand.read(phrase, isAddressed: true) != nil, "\(phrase)") }
    }

    /// Talk on a set must not press the shutter.
    @Test(arguments: ["don't shoot yet", "can you pick that up for me", "let's shoot the next one after lunch", "that's a nice set", "we have two stops on the way", "it is 400 degrees", "please", "",
                      "shoot me an email", "the red one looks better", "I'd reject that offer", "move the light two feet down", "back in five minutes"])
    func leavesTalkAlone(_ text: String) {
        #expect(SpokenCommand.read(text) == nil, "\(String(describing: SpokenCommand.read(text)))")
    }

    @Test func listensForItsName() {
        #expect(SpokenCommand.orders(in: "Hold still. Camera, next set!", after: "Camera") == ["next set"])
        #expect(SpokenCommand.orders(in: "Move the camera over here. Camera shoot", after: "Camera") == ["shoot"])
        #expect(SpokenCommand.orders(in: "hey camera", after: "Camera") == [""])
        #expect(SpokenCommand.orders(in: "next set", after: "Camera") == nil)
        #expect(SpokenCommand.orders(in: "Hey Lens, shoot", after: "hey lens") == ["shoot"])
    }

    /// Without a pause, the Mac writes several sentences down as one.
    @Test func hearsEveryOrderInOneBreath() {
        #expect(SpokenCommand.orders(in: "Camera, next set. Camera, two stops down.", after: "Camera") == ["next set", "two stops down"])
        #expect(SpokenCommand.orders(in: "Camera, next set, lipstick. Hey camera, ISO 400. And camera, shoot", after: "Camera") == ["next set lipstick", "iso 400", "shoot"])
        // Talk about a camera is no order, and what came before it is not either.
        #expect(SpokenCommand.orders(in: "Put the camera back. Camera, shoot", after: "Camera") == ["shoot"])
        #expect(SpokenCommand.orders(in: "Camera two is broken. Camera, shoot", after: "Camera") == ["shoot"])
        #expect(SpokenCommand.orders(in: "Camera, camera, shoot", after: "Camera") == ["shoot"])
        #expect(SpokenCommand.orders(in: "Camera, next set. Camera", after: "Camera") == ["next set", ""])
    }

    /// How the Mac may write the name down.
    @Test func forgivesTheNameOneLetter() {
        for heard in ["Cameras, next set", "Kamera next set", "camera's next set", "Camra, next set", "Hey Camara next set"] { #expect(SpokenCommand.orders(in: heard, after: "Camera") == ["next set"], "\(heard)") }
        for heard in ["Cam next set", "Pamela next set", "Cameraman next set", "came next set"] { #expect(SpokenCommand.orders(in: heard, after: "Camera") == nil, "\(heard)") }
        // A short name has too many neighbors.
        #expect(SpokenCommand.orders(in: "Ben, next set", after: "Ken") == nil)
    }

    @Test func saysWhatItDid() {
        #expect(SpokenCommand.stops(.aperture, -2).words == "Aperture 2 stops darker")
        #expect(SpokenCommand.change(.aperture, "5.6").words == "Aperture f/5.6")
        #expect(SpokenCommand.nextSet("Blue cups").words == "Set “Blue cups”")
    }

    @Test func namesTheNextSet() {
        #expect(NextSet.name(after: "", existing: []) == "Set 2")
        #expect(NextSet.name(after: "Cups", existing: ["Cups"]) == "Cups 2")
        #expect(NextSet.name(after: "Look 3", existing: ["Look 3", "look 4"]) == "Look 5")
        #expect(NextSet.name(after: "12", existing: []) == "Set 13")
    }
}
