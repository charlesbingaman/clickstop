import Cameras
import Foundation

/// For sentences that the fixed rules do not know, such as "get a little more light in here". A language model on this Mac says
/// which of the app's own commands were meant. It may choose only from this list, and what it says is checked against the words
/// that were really heard: a number that nobody said never reaches the camera, and without a word for it no photo is taken.
public enum PlainWords {
    /// One step as the model writes it down.
    public struct Step: Equatable, Sendable {
        public var action: String
        public var value: String

        public init(_ action: String, _ value: String = "") { (self.action, self.value) = (action, value) }
    }

    /// The names that the model may use, what they mean to it, and the same in the words of the rules. "#" is the value.
    private static let actions: [(name: String, about: String, phrase: String)] = [
        ("take_photo", "take photos; value is how many, if said", "take a photo"), ("focus", "focus the lens", "focus"),
        ("set_aperture", "value is the f-number", "f #"), ("set_shutter", "value is the time, such as 1/125 or 2 seconds", "shutter #"), ("set_iso", "value is the ISO", "iso #"),
        ("set_compensation", "exposure compensation; value such as +1 or -0.3", "exposure compensation #"), ("set_kelvin", "color temperature in kelvin", "# kelvin"),
        ("set_white_balance", "value is daylight, shade, cloudy, tungsten, fluorescent, flash or auto", "white balance #"), ("set_mode", "value is manual, aperture priority, shutter priority or program", "#"),
        ("brighter", "more light in the picture; value is the number of stops, if said", "# brighter"), ("darker", "less light in the picture; value is the number of stops, if said", "# darker"),
        ("open_aperture", "wider lens opening, blurrier background", "open up"), ("close_aperture", "smaller lens opening, more in focus", "stop down"),
        ("faster_shutter", "freeze movement", "faster shutter"), ("slower_shutter", "blur movement", "slower shutter"), ("raise_iso", "higher ISO", "raise the iso"), ("lower_iso", "lower ISO, less noise", "lower the iso"),
        ("warmer", "warmer, more yellow colors", "warmer"), ("cooler", "cooler, bluer colors", "cooler"),
        ("next_photo", "go to the next photo", "next photo"), ("previous_photo", "go back one photo", "previous photo"), ("newest_photo", "show the photo just taken", "latest photo"),
        ("zoom_in", "look closer at the photo", "zoom in"), ("zoom_out", "show the whole photo again", "zoom out"), ("compare", "put photos side by side", "compare"), ("stop_comparing", "one photo again", "stop comparing"),
        ("pick", "mark the photo as a good one", "pick"), ("reject", "mark the photo as a bad one", "reject"), ("rate", "value is the number of stars, 1 to 5", "# stars"), ("label", "value is red, yellow, green, blue or purple", "label #"),
        ("clear_marks", "remove the marks", "clear marks"), ("undo", "take back the last change", "undo"),
        ("new_set", "begin the next set of the shoot; value is its name, if said", "next set"), ("check_dust", "look for dust, hair and flaws", "check for dust"), ("use_as_reference", "compare the set with this photo from now on", "use as reference"),
        ("live_view", "show what the camera sees now", "live view"), ("library", "show all photos", "show photos"), ("start_recording", "record a movie", "start recording"), ("stop_recording", "end the movie", "stop recording"),
    ]

    public static var names: [String] { actions.map(\.name) }

    public static let task = """
        You turn what a photographer says during a shoot into steps for a camera app. Use only these actions:
        \(actions.map { "\($0.name): \($0.about)" }.joined(separator: "\n"))
        Write one step for each thing the photographer wants, in the order in which it was said. Leave out nothing and add nothing. \
        Copy numbers exactly as they were said, and leave the value empty if none was said. \
        If the words are talk between people, a question, or nothing that these actions can do, write no steps at all.
        "a bit more light in here and then grab one" is brighter, take_photo. "blur the background more" is open_aperture. \
        "compare these two and zoom in" is compare, zoom_in. "it's heavy, isn't it" has no steps.
        """

    /// Whether it makes sense to ask. "Don't shoot yet" must not become a photo.
    public static func isWorthAsking(_ text: String) -> Bool {
        let words = SpokenGrammar.words(in: text).map(\.text)
        return (2...40).contains(words.count) && !words.contains { SpokenGrammar.conditions.contains($0) || SpokenGrammar.negations.contains($0) }
    }

    /// What is left of the steps once each was checked against the words. Nil if one of them is made up, because then the others may be, too.
    public static func commands(_ steps: [Step], heard text: String) -> [SpokenCommand]? {
        let words = SpokenGrammar.words(in: text).map(\.text), numbers = numbers(in: words)
        var all: [SpokenCommand] = []
        for step in steps.prefix(12) {
            guard let action = actions.first(where: { $0.name == step.action }) else { return nil }
            var value = step.value.trimmingCharacters(in: CharacterSet(charactersIn: " \"'.,")).lowercased()
            if ["none", "empty", "n/a", "null"].contains(value) { value = "" }
            let said = SpokenGrammar.words(in: value).map(\.text)
            // Every number of the value was said, and every name, too.
            let own = said[...].indices.compactMap { SpokenNumber.readings(said[$0...]).last?.value }
            guard own.allSatisfy({ number in numbers.contains { abs($0 - number) < 0.0005 || abs($0 - 1 / max(number, 0.0001)) < 0.0005 } }) else { return nil }
            let phrase: String
            switch action.name {
            case "take_photo":
                guard words.contains(where: { word in ["photo", "shoot", "shot", "pic", "frame", "fire", "captur", "snap", "click", "take", "image", "grab", "shutter", "another", "exposure"].contains(where: word.hasPrefix) }) else { return nil }
                phrase = own.first.map { $0 > 1 ? "take \(Int($0)) photos" : action.phrase } ?? action.phrase
            case "new_set":
                guard words.contains(where: { ["set", "look", "setup", "scene", "arrangement", "dish", "outfit"].contains($0) }) else { return nil }
                phrase = !said.isEmpty && said.allSatisfy(words.contains) ? "next set called \(value)" : action.phrase
            case "brighter", "darker": phrase = own.isEmpty && !["half", "third"].contains(where: said.contains) ? action.name : action.phrase.replacingOccurrences(of: "#", with: value.contains("stop") ? value : "\(value) stops")
            case "set_mode": phrase = value.hasSuffix("priority") ? value : "\(value.replacingOccurrences(of: " mode", with: "")) mode"
            default:
                if action.phrase.contains("#"), value.isEmpty { return nil }
                phrase = action.phrase.replacingOccurrences(of: "#", with: value.replacingOccurrences(of: "f/", with: ""))
            }
            guard let command = SpokenCommand.read(phrase, isAddressed: true) else { return nil }
            all += command
        }
        return all
    }

    /// All that could be a number in the sentence.
    private static func numbers(in words: [String]) -> [Double] {
        var all: [Double] = []
        for place in words.indices {
            all += (SpokenNumber.readings(words[place...]) + SpokenNumber.parts(words[place...])).map(\.value)
            // "two eight" is 2.8, "f4" is 4, and "28" can be 2.8.
            let pair = words[place...].prefix(2).compactMap { SpokenNumber([$0]) }.map(\.value)
            if pair.count == 2, pair.allSatisfy({ $0 < 10 }) { all.append(pair[0] + pair[1] / 10) }
            if let number = Double(words[place].drop { $0.isLetter }) { all += [number, number / 10] }
            if ["a", "an", "another"].contains(words[place]) { all.append(1) }
            if words[place] == "couple" { all.append(2) }
        }
        return all
    }
}
