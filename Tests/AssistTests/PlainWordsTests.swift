import Testing
@testable import Assist

/// What a language model says is not believed without a word for it.
@Suite struct PlainWordsTests {
    @Test func everyActionIsACommand() {
        let values = ["take_photo": "3", "set_aperture": "2.8", "set_shutter": "1/250", "set_iso": "400", "set_compensation": "+1", "set_kelvin": "5600", "set_white_balance": "daylight", "set_mode": "manual",
                      "brighter": "1/3", "darker": "2 stops", "rate": "4", "label": "red", "new_set": "blue cups"]
        let heard = "take 3 photos f 2.8 1/250 ISO 400 plus 1 5600 daylight manual a third 1/3 2 stops 4 stars red next set blue cups"
        for name in PlainWords.names { #expect(PlainWords.commands([.init(name, values[name] ?? "")], heard: heard)?.isEmpty == false, "\(name)") }
        #expect(PlainWords.commands([.init("take_photo", "3")], heard: heard) == [.shoot, .shoot, .shoot])
        #expect(PlainWords.commands([.init("new_set", "Blue cups")], heard: heard) == [.nextSet("Blue cups")])
    }

    @Test func believesOnlyWhatWasSaid() {
        #expect(PlainWords.commands([.init("open_aperture"), .init("take_photo")], heard: "blur the background more and grab one") == [.stops(.aperture, 1), .shoot])
        #expect(PlainWords.commands([.init("set_aperture", "f/2.8")], heard: "go to two eight on the lens") == [.change(.aperture, "2.8")])
        #expect(PlainWords.commands([.init("set_shutter", "1/250")], heard: "I need a two fiftieth here") == [.change(.shutterSpeed, "1/250")])
        // Made up: a number, a photo, a name, an action.
        #expect(PlainWords.commands([.init("set_iso", "3200")], heard: "it is a bit noisy, lower the ISO") == nil)
        #expect(PlainWords.commands([.init("brighter"), .init("take_photo")], heard: "a bit more light in here") == nil)
        #expect(PlainWords.commands([.init("new_set", "Dinner")], heard: "new set for the next dish") == [.nextSet(nil)])
        #expect(PlainWords.commands([.init("format_card")], heard: "format the card") == nil)
        #expect(PlainWords.commands([], heard: "it is heavy, isn't it") == [])
    }

    @Test func doesNotAskAboutEverything() {
        #expect(PlainWords.isWorthAsking("get a little more light in here"))
        for text in ["don't shoot yet", "take one when I say so", "banana", ""] { #expect(!PlainWords.isWorthAsking(text), "\(text)") }
    }
}
