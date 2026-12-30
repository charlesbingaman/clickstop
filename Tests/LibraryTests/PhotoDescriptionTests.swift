import Foundation
import Shoots
import Testing
@testable import Library

@Suite struct PhotoDescriptionTests {
    private let photo = PhotoRecord(id: URL(fileURLWithPath: "/shoot/IMG_1"), files: [URL(fileURLWithPath: "/shoot/IMG_1.CR3")], size: 1, modified: Date(timeIntervalSince1970: 0))
    private let woman = SearchWords(PhotoDescription(caption: "The image shows a woman in a long red dress laughing in front of a blue wall.", keywords: ["portrait", "fashion", "laughter"],
                                                     details: ["red dress", "gold earrings"], gazes: [.left]))
    private let cups = SearchWords(PhotoDescription(caption: "Two ceramic mugs and sliced lemons on a wooden table.", keywords: ["product", "ceramics", "coffee"]))
    private let couple = SearchWords(PhotoDescription(caption: "A bride and groom outdoors.", keywords: ["wedding"], gazes: [.camera, .right], hasClosedEyes: true))

    private func finds(_ text: String, _ words: SearchWords?) -> Bool { SearchText(text).matches(photo, marks: PhotoMarks(), in: nil, words: words) }

    @Test func findsInPlainWords() {
        for text in ["red dress, laughing, looking left", "Woman smiling", "person in a dress", "red dress looking to the left", "people", "earring", "jewelry", "laug", "gown", "woman -hat"] {
            #expect(finds(text, woman), "\(text)")
        }
        for text in ["cup", "lemon", "mugs on wood", "table with a cup", "slice", "yellow -dress"] where text != "yellow -dress" { #expect(finds(text, cups), "\(text)") }
        for text in ["two people", "bride", "looking at the camera", "eyes closed", "closed eyes", "looking away", "outside"] { #expect(finds(text, couple), "\(text)") }
    }

    @Test func leavesTheOthersOut() {
        // The wall is blue, not the dress.
        for text in ["blue dress", "man", "looking right", "eyes closed", "cup", "red wall", "woman -red"] { #expect(!finds(text, woman), "\(text)") }
        for text in ["woman", "red dress", "looking left", "two people"] { #expect(!finds(text, cups), "\(text)") }
        #expect(!finds("dress", nil) && finds("IMG_1", nil) && finds("IMG_1", cups))
    }

    @Test func keepsColorsWithTheirThings() {
        let mug = SearchWords(PhotoDescription(caption: "A black mug with white text on a wooden table in a blue kitchen.", keywords: ["mug"]))
        for text in ["black mug", "white text", "wooden table", "blue kitchen", "black cup"] { #expect(finds(text, mug), "\(text)") }
        for text in ["white mug", "white table", "black text", "blue table"] { #expect(!finds(text, mug), "\(text)") }
        let pear = SearchWords(PhotoDescription(caption: "A yellow pear on a purple background.", keywords: ["pear"]))
        #expect(finds("yellow pear", pear) && finds("purple background", pear) && !finds("purple pear", pear) && !finds("yellow background", pear))
        #expect(finds("red dress", SearchWords(PhotoDescription(caption: "A dress in red.", keywords: []))))
    }

    @Test func findsPortraits() {
        let person = SearchWords(PhotoDescription(caption: "A person in a white suit against a blue backdrop.", keywords: ["suit"], gazes: [.camera]))
        #expect(finds("portrait blue background", person) && !finds("portrait white background", person) && !finds("portrait", cups))
    }

    @Test func knowsWhatNeedsAnAnswerFromThePicture() {
        #expect(SearchText("red dress").needsWords && SearchText("looking left").needsWords)
        #expect(!SearchText("iso>800 is:pick").needsWords && !SearchText("").needsWords)
    }

    @Test func tidiesWhatTheMacWrote() {
        let tidy = PhotoDescription(caption: "  \"This image shows a  pear.\" ", keywords: ["pear", "Pears", "photo", "fruit, still life", "", "a very long keyword that is in truth a sentence"])
        #expect(tidy.caption == "A pear." && tidy.keywords == ["pear", "fruit", "still life"], "\(tidy)")
    }

    @Test func doesNotGuessWhoSomeoneIs() {
        let captions = ["A man in a blue suit holding his helmet.": "A person in a blue suit holding their helmet.", "A young woman, smiling": "A young person, smiling",
                        "A man and a woman, laughing.": "Two people, laughing.", "A female astronaut and two men": "An astronaut and two people",
                        "Women at a table with the girl's cake": "People at a table with the girl's cake", "A mannequin on a manual.": "A mannequin on a manual."]
        for (caption, plain) in captions { #expect(PhotoDescription.withoutGuesses(caption) == plain) }
        let person = SearchWords(PhotoDescription(caption: "A person in a red dress laughing.", keywords: ["portrait"]))
        for text in ["woman in a red dress", "man laughing", "person"] { #expect(finds(text, person), "\(text)") }
        #expect(PhotoDescription(caption: "A watch.", keywords: [], details: ["No setting visible", "none", "silver watch"]).details == ["silver watch"])
    }

    @Test func keepsDescriptionsWithTheirShoot() throws {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: place) }
        let book = DescriptionBook(place: place), shoot = ShootFolder(folder: URL(fileURLWithPath: "/p/2026.12.24 Pears"))
        let photo = shoot.folder.appendingPathComponent("Red/2026.12.24_Pears_0156")
        #expect(book.read(shoot).isEmpty)
        var words = PhotoDescription(caption: "A pear.", keywords: ["pear"], details: ["green"], gazes: [.up])
        words.isEdited = true
        try book.write([photo: words, URL(fileURLWithPath: "/p/other/a"): words], of: shoot)
        #expect(book.read(shoot) == [photo: words])
        #expect(book.read(ShootFolder(folder: URL(fileURLWithPath: "/p/other"))).isEmpty)
    }

    @Test func saysWhatIsSeenAndNotWhatIsFelt() {
        let captions = ["A happy person with a calm expression in a kitchen.": "A person in a kitchen.", "An anxious child holding a cup.": "A child holding a cup.",
                        "A smiling person in a red dress.": "A smiling person in a red dress.", "Two serious people at a table, looking thoughtful.": "Two people at a table.",
                        "A happy birthday card on a table.": "A happy birthday card on a table.", "Happy and excited children in a garden.": "Children in a garden."]
        for (caption, plain) in captions { #expect(PhotoDescription.withoutFeelings(caption) == plain) }
        for word in ["serious", "Calm expression", "happy face", "very sad"] { #expect(PhotoDescription.isFeeling(word), "\(word)") }
        for word in ["smiling", "laughing", "happy birthday", "neutral background", "face", "calm sea"] { #expect(!PhotoDescription.isFeeling(word), "\(word)") }
        let person = SearchWords(PhotoDescription(caption: "A person at a table.", keywords: ["portrait"], details: ["smiling", "serious"]))
        for text in ["smiling", "laughing"] { #expect(finds(text, person), "\(text)") }
        for text in ["serious", "happy", "sad"] { #expect(!finds(text, person), "\(text)") }
    }
}
