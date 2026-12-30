import Foundation

/// What can be seen in a photo, in words. The Mac writes it by itself and can be wrong, until someone corrects it.
public struct PhotoDescription: Codable, Equatable, Sendable {
    /// Where a face looks, as seen in the picture.
    public enum Gaze: String, Codable, CaseIterable, Sendable { case camera, left, right, up, down }

    /// One sentence.
    public var caption: String
    public var keywords: [String]
    /// More to find the photo by, such as clothes and colors. Not sent to other apps.
    public var details: [String]
    /// One for each face, the main person first.
    public var gazes: [Gaze]
    public var hasClosedEyes: Bool
    /// Whether someone wrote or corrected it. Then the Mac leaves it alone.
    public var isEdited = false

    public init(caption: String, keywords: [String], details: [String] = [], gazes: [Gaze] = [], hasClosedEyes: Bool = false) {
        self.caption = Self.tidy(caption: caption)
        self.keywords = Self.tidy(keywords: keywords)
        self.details = details.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && !Self.saysNothing($0) }
        (self.gazes, self.hasClosedEyes) = (gazes, hasClosedEyes)
    }

    public var isEmpty: Bool { caption.isEmpty && keywords.isEmpty }

    /// The model likes to go on where there is nothing to say: "none", "no setting visible".
    private static func saysNothing(_ text: String) -> Bool {
        let text = text.lowercased()
        return ["none", "n/a", "unknown", "empty"].contains(text) || text.hasPrefix("no ") || text.contains("not visible") || text.contains("cannot be seen")
    }

    /// Whether someone is a man or a woman cannot be seen, and the model gets it wrong. So it is a person here.
    public static func withoutGuesses(_ text: String) -> String {
        let one = ["man", "woman", "lady", "gentleman", "guy"], many = ["men", "women", "ladies", "gentlemen", "guys"]
        let others = ["boy": "child", "girl": "child", "boys": "children", "girls": "children", "his": "their", "her": "their", "he": "the person", "she": "the person", "himself": "themself", "herself": "themself"]
        var words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        func core(_ word: String) -> String { word.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        // "A man and a woman"
        if let place = words.indices.first(where: { place in
            guard place + 4 < words.count else { return false }
            let part = words[place...(place + 4)].map(core)
            return ["a", "an"].contains(part[0]) && one.contains(part[1]) && part[2] == "and" && ["a", "an", "another"].contains(part[3]) && one.contains(part[4])
        }) {
            let end = words[place + 4].drop(while: \.isLetter)
            words.replaceSubrange(place...(place + 4), with: [words[place].first == "A" ? "Two" : "two", "people" + end])
        }
        // "A female astronaut"
        while let place = words.firstIndex(where: { ["male", "female"].contains(core($0)) }), place + 1 < words.count {
            words.remove(at: place)
            if place > 0, ["a", "an"].contains(words[place - 1].lowercased()) {
                words[place - 1] = String(words[place - 1].prefix(1)) + ("aeiou".contains(words[place].lowercased().prefix(1)) ? "n" : "")
            }
        }
        return words.map { word in
            let own = core(word)
            guard let new = one.contains(own) ? "person" : many.contains(own) ? "people" : others[own], let place = word.range(of: own, options: .caseInsensitive) else { return word }
            return word.replacingCharacters(in: place, with: word[place].first?.isUppercase == true ? new.prefix(1).uppercased() + new.dropFirst() : new)
        }.joined(separator: " ")
    }

    /// What someone feels cannot be seen either, and the EU has strict rules for software that judges it. A smile can be seen
    /// and stays, "happy" and "serious" go.
    private static let feelings: Set<String> = [
        "afraid", "amused", "angry", "annoyed", "anxious", "ashamed", "bored", "calm", "cheerful", "confident", "confused", "content", "contented", "delighted", "depressed", "determined", "disgusted",
        "embarrassed", "emotional", "excited", "fearful", "frustrated", "gloomy", "happy", "joyful", "melancholic", "melancholy", "nervous", "neutral", "pensive", "proud", "relaxed", "sad", "satisfied",
        "scared", "serene", "serious", "shy", "somber", "stern", "stressed", "surprised", "tense", "thoughtful", "unhappy", "upset", "worried", "happiness", "joy", "sadness", "anger", "fear", "surprise",
    ]

    /// Whether a keyword says nothing but a feeling, such as "serious" or "calm expression".
    public static func isFeeling(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init), around: Set<String> = ["a", "an", "and", "very", "slightly", "look", "looking", "expression", "face", "mood", "emotion", "person", "people"]
        return words.contains(where: feelings.contains) && words.allSatisfy { feelings.contains($0) || around.contains($0) }
    }

    /// "A happy person with a calm expression in a kitchen" becomes "A person in a kitchen". Things keep their words, as in "a happy birthday card".
    public static func withoutFeelings(_ text: String) -> String {
        let some = "(?:" + feelings.sorted().joined(separator: "|") + ")", several = "\\b(?:(?:very|slightly) )?\(some)(?:(?:,| and|, and) \(some))*"
        var text = text
        for (pattern, new) in [
            (",? (?:with|and|wearing|has|having) (?:an? |their )?\(several) (?:facial )?(?:expression|look|face|gaze|mood)s?(?: on their faces?)?\\b", ""),
            (",? (?:looking|looks|appearing|appears|seeming|seems|feeling|feels) \(several)\\b", ""),
            ("\\b([Aa])n? \(several) (?=(?:young |small |little )?(?:person|child|baby|couple|family|group|crowd|bride|groom|model|chef|toddler|teenager)\\b)", "$1 "),
            ("\(several) (?=(?:young |small |little )?(?:people|children|babies|faces|friends)\\b)", ""),
        ] { text = text.replacingOccurrences(of: pattern, with: new, options: [.regularExpression, .caseInsensitive]) }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Says what is there instead of "This image shows".
    static func tidy(caption: String) -> String {
        var text = caption.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{201C}\u{201D} "))
        let leads = ["the image shows ", "this image shows ", "the photo shows ", "this photo shows ", "an image of ", "a photo of ", "a photograph of ", "the image depicts ", "the photo depicts ",
                     "the image features ", "the photo features ", "this is a photo of ", "a close-up photo of ", "the picture shows "]
        if let lead = leads.first(where: { text.lowercased().hasPrefix($0) }) { text = String(text.dropFirst(lead.count)) }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Each word once, without those that fit every photo.
    public static func tidy(keywords: [String]) -> [String] {
        let empty: Set<String> = ["photo", "photography", "image", "picture", "photograph", "professional", "high quality", "beautiful", "scene", "none", "unknown", "n/a", "no people", "no text"]
        var seen: Set<String> = [], tidy: [String] = []
        for keyword in keywords.flatMap({ $0.split(whereSeparator: { ",;\n".contains($0) }) }) {
            let word = keyword.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\"#.*-\u{2022} "))
            // A keyword is a word or a few, not a sentence.
            guard !word.isEmpty, word.count <= 40, word.split(separator: " ").count <= 4, !empty.contains(word.lowercased()) else { continue }
            if seen.insert(SearchWords.stems(word).joined(separator: " ")).inserted { tidy.append(word) }
        }
        return Array(tidy.prefix(20))
    }
}

/// The words of a description, ready to be searched quickly.
public struct SearchWords: Sendable {
    /// In order, with an empty one between sentences and keywords.
    private let order: [String]
    private let words: Set<String>
    let gazes: Set<PhotoDescription.Gaze>
    let faces: Int
    let hasClosedEyes: Bool

    public init(_ description: PhotoDescription) {
        // Descriptions from before may still have a feeling in them.
        order = ([description.caption] + description.keywords + description.details.filter { !PhotoDescription.isFeeling($0) }).flatMap(Self.parts)
        // A photo of someone is a portrait, though the Mac seldom says so.
        words = Set(order).subtracting([""]).union(description.gazes.isEmpty ? [] : ["portrait"])
        (gazes, faces, hasClosedEyes) = (Set(description.gazes), description.gazes.count, description.hasClosedEyes)
    }

    func has(_ meanings: Set<String>) -> Bool { !words.isDisjoint(with: meanings) }
    /// For a word that is still being typed.
    func has(start: String) -> Bool { words.contains { $0.hasPrefix(start) } }

    /// Whether a color belongs to a thing, as in "a long red dress" or "a dress in red", and not just to the wall behind it.
    func has(_ color: Set<String>, on thing: Set<String>) -> Bool {
        order.indices.contains { place in
            guard color.contains(order[place]) else { return false }
            // The color of "a cup in a white kitchen" is that of the kitchen.
            let isLast = order[place + 1].isEmpty
            return order[(place + 1)...].prefix(3).prefix { !$0.isEmpty }.contains(where: thing.contains) || isLast && place > 0 && thing.contains(order[place - 1])
        }
    }

    // MARK: Words

    static let small: Set<String> = ["a", "an", "the", "of", "in", "on", "at", "with", "and", "or", "to", "is", "are", "her", "his", "their", "its", "wearing", "while", "from", "by", "some"]
    static let colors: Set<String> = ["red", "orange", "yellow", "green", "blue", "purple", "pink", "brown", "black", "white", "gray", "grey", "gold", "silver", "beige"]

    /// With an empty word where something else begins, so that "a black mug with white text on a table" has neither a white mug nor a white table.
    private static func parts(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).split { ["with", "on", "at", "by", "from", "while"].contains($0.lowercased()) }
            .flatMap { stems($0.joined(separator: " ")) + [""] }
    }

    static func stems(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !small.contains($0) }.map(stem)
    }

    /// "laughing", "laughs" and "laughed" are one word here. Rough, and the same for both sides, which is all it takes.
    static func stem(_ word: String) -> String {
        var word = word
        if word.count > 4, word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
        if word.count > 4, ["sses", "shes", "ches", "xes"].contains(where: word.hasSuffix) { word.removeLast(2) }
        else if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us") { word.removeLast() }
        for ending in ["ing", "ed"] where word.count >= ending.count + 3 && word.hasSuffix(ending) && word.dropLast(ending.count).contains(where: { "aeiouy".contains($0) }) {
            word.removeLast(ending.count)
            if word.count > 3, let last = word.last, word.dropLast().last == last, !"lsz".contains(last) { word.removeLast() }
            break
        }
        if word.count > 3, word.hasSuffix("e") { word.removeLast() }
        return word
    }

    /// What someone means with a word: the word itself, and narrower or equal ones. "Person" finds a woman, "woman" finds no man.
    static func meanings(of word: String) -> Set<String> {
        let own = stems(word)
        return own.reduce(into: Set(own)) { $0.formUnion(kin[$1] ?? []) }
    }

    private static let kin: [String: Set<String>] = {
        // Each of the first words finds the others of its row.
        let same = ["laughing smiling grinning laughter smile", "woman lady female", "man male gentleman guy", "kid child boy girl toddler children",
                    "baby infant newborn", "sunglasses shades", "glasses eyeglasses spectacles", "outdoors outside outdoor", "indoors inside indoor", "couch sofa", "cup mug teacup", "sneakers trainers shoes",
                    "phone smartphone cellphone", "gray grey", "bottle flask vial", "dish plate bowl", "dessert cake pastry", "closeup macro", "sea ocean", "photographer camera", "wood wooden", "hat cap beanie", "dress gown", "background backdrop"]
        // The Mac writes "person" for everyone, so these find all people it described.
        let wide = ["woman person people", "man person people", "women people person", "men people person", "girl child children", "boy child children",
                    "person woman man girl boy child lady people model bride groom", "people person woman man group crowd couple family women men", "portrait headshot face", "food dish meal fruit vegetable bread cake dessert pastry meat fish pasta soup salad cheese pizza burger",
                    "fruit apple pear orange lemon berry strawberry grape banana peach fig", "drink coffee tea wine beer juice cocktail water", "clothes dress shirt jacket coat suit skirt sweater", "shoes sneakers boots heels sandals",
                    "jewelry ring necklace earring bracelet watch", "cosmetics lipstick cream perfume makeup serum", "flower rose tulip lily bouquet blossom", "animal dog cat bird horse", "product bottle box package jar",
                    "red crimson scarlet burgundy maroon", "blue navy teal turquoise azure", "green olive emerald lime", "purple violet lavender lilac", "brown tan beige", "pink magenta rose", "yellow gold mustard", "white cream ivory", "orange amber"]
        var kin: [String: Set<String>] = [:]
        for row in same.map(stems) { for word in row { kin[word, default: []].formUnion(row) } }
        for row in wide.map(stems) { kin[row[0], default: []].formUnion(row) }
        return kin
    }()
}
