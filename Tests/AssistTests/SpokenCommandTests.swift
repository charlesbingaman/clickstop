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

    @Test func namesASetWithoutCalled() {
        #expect(SpokenCommand.read("Next set, lipstick.", isAddressed: true) == [.nextSet("Lipstick")])
        #expect(SpokenCommand.read("new set blue cups", isAddressed: true) == [.nextSet("Blue cups")])
        #expect(SpokenCommand.read("Next set, 2 stops down. Mark the one.", isAddressed: true) == [.nextSet(nil), .stops(nil, -2), .act(.flag(.pick))])
        #expect(SpokenCommand.read("next set please", isAddressed: true) == [.nextSet(nil)])
        for text in ["next set mark", "next set two stops", "next set is where the lamp goes over there", "next set everyone"] { #expect(SpokenCommand.read(text, isAddressed: true) == nil, "\(text)") }
        #expect(SpokenCommand.read("Next set, lipstick.") == nil)
    }

    @Test func everyExampleWorks() {
        for phrase in SpokenCommand.examples.flatMap(\.phrases) { #expect(SpokenCommand.read(phrase)?.count == 1, "\(phrase)") }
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
