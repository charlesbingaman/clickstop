import Foundation
import Testing
@testable import Words

@Suite struct WordsTests {
    private let german = WordTable(language: "de") { key in
        ["Take Photo": "Foto aufnehmen", "%@ photos": "%@ Fotos", "%@ of %@": "%2$@: %1$@", "Open|verb": "Öffnen", "Open": "Offen", "%@ at 100%%": "%@ bei 100 %%"][key]
    }

    private func say(_ phrase: Phrase, _ context: String? = nil, in table: WordTable) -> String { table.text(phrase.key, phrase.values, context) }

    @Test func englishStaysAsItIsWritten() {
        #expect(loc("Take Photo") == "Take Photo")
        #expect(loc("\(3) photos at 100%") == "3 photos at 100%")
        #expect(loc("100%") == "100%")
        #expect(loc(key: "%@ photos", "3") == "3 photos")
        #expect(both(["exposure", "tint"]) == "exposure and tint")
    }

    @Test func translationsPutTheValuesIn() {
        #expect(say("Take Photo", in: german) == "Foto aufnehmen")
        #expect(say("\(3) photos", in: german) == "3 Fotos")
        #expect(say("\("a") of \("b")", in: german) == "b: a")
        #expect(say("\("Kleid") at 100%", in: german) == "Kleid bei 100 %")
        // A percent sign or a placeholder in a name that someone typed stays one.
        #expect(say("\("50%@") photos", in: german) == "50%@ Fotos")
    }

    @Test func aContextTellsTwoMeaningsApart() {
        #expect(say("Open", "verb", in: german) == "Öffnen")
        #expect(say("Open", in: german) == "Offen")
        #expect(say("Open", "unknown", in: german) == "Offen")
    }

    @Test func whatIsMissingIsShownInEnglish() {
        #expect(say("Not translated: \(5)", in: german) == "Not translated: 5")
    }
}
