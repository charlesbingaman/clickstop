import Cameras
import Foundation
import Shoots

/// Something the photographer said to the app. It is understood here, without asking any service.
public enum SpokenCommand: Equatable, Sendable {
    case shoot, focus
    /// Nil if no name was said.
    case nextSet(String?)
    /// More is brighter. Nil if no setting was named.
    case stops(CameraSetting?, Double)
    /// As it would be typed into the dial: "5.6", "1/250", "Daylight".
    case change(CameraSetting, String)
    /// Marks, and going from photo to photo.
    case act(MarkAction)
    case latest, undo
    case makeReference, findFlaws
    case showLiveView, showPhotos
    case stopListening

    /// The word before a command, so that talk on the set is left alone.
    public static let usualName = "Camera"

    /// What someone can say, for the list in the app.
    public static let examples: [(title: String, phrases: [String])] = [
        ("Shooting", ["Shoot", "Focus", "Next set", "Next set called blue cups"]),
        ("Light", ["Two stops down", "A third of a stop up", "Brighter", "Aperture one stop up", "f 5.6", "ISO 400", "Shutter 1/250", "5600 kelvin"]),
        ("Marks", ["Mark that one", "Reject", "Four stars", "Red", "Clear marks", "Undo"]),
        ("Photos", ["Next photo", "Previous photo", "Latest", "Zoom", "Compare", "Live view"]),
        ("Set", ["Use as reference", "Check for dust"]),
        ("Listening", ["Stop listening"]),
    ]

    private static let phrases: [(words: [String], command: SpokenCommand)] = {
        let table: [(SpokenCommand, [String])] = [
            (.shoot, ["shoot", "take a photo", "take the photo", "take a picture", "take the picture", "take one", "take another", "take another one", "one more", "fire", "capture"]),
            (.focus, ["focus", "autofocus", "auto focus", "focus again", "refocus"]),
            (.act(.flag(.pick)), ["pick", "pick it", "pick that", "pick this", "pick that one", "pick this one", "mark it", "mark that", "mark this", "mark that one", "mark this one", "mark the one",
                                  "keep it", "keep that", "keep that one", "keep this one", "flag it", "flag that one", "that's the one", "love it"]),
            (.act(.flag(.reject)), ["reject", "reject it", "reject that", "reject this", "reject that one", "reject this one", "not that one", "not this one"]),
            (.act(.flag(nil)), ["unflag", "no flag", "remove the flag", "unmark", "unmark it", "unmark that one"]),
            (.act(.clear), ["clear marks", "clear the marks", "clear all marks"]),
            (.act(.color(nil)), ["no color", "no label", "remove the color", "remove the label"]),
            (.act(.stars(0)), ["no stars", "zero stars", "remove the stars"]),
            (.act(.next), ["next", "next photo", "next picture", "next one", "forward"]),
            (.act(.previous), ["previous", "previous photo", "previous picture", "previous one", "back", "go back", "last one", "one back"]),
            (.act(.nextGroup), ["next group", "next burst"]),
            (.act(.previousGroup), ["previous group", "previous burst"]),
            (.act(.zoom), ["zoom", "zoom in", "zoom out", "show focus", "check focus", "check the focus"]),
            (.act(.compare), ["compare", "compare them", "compare these"]),
            (.latest, ["latest", "latest photo", "latest picture", "newest", "newest photo", "show the latest", "show the latest photo", "show the last one"]),
            (.undo, ["undo", "undo that", "undo it", "take that back"]),
            (.makeReference, ["use as reference", "use as a reference", "use as the reference", "use this as reference", "use this as a reference", "use this as the reference", "use that as the reference",
                              "make this the reference", "this is the reference", "set reference", "set the reference"]),
            (.findFlaws, ["check for dust", "check for flaws", "find flaws", "find dust", "look for dust", "look for flaws", "any dust", "is it clean"]),
            (.showLiveView, ["live view", "show live view", "back to live view", "live"]),
            (.showPhotos, ["library", "show the library", "show photos", "show the photos"]),
            (.stopListening, ["stop listening", "stop voice", "voice off"]),
            (.stops(nil, 1.0 / 3), ["brighter", "a bit brighter", "a little brighter", "lighter"]),
            (.stops(nil, -1.0 / 3), ["darker", "a bit darker", "a little darker"]),
            (.stops(.aperture, -1), ["stop down", "close down"]),
            (.stops(.aperture, 1), ["open up"]),
            (.change(.whiteBalance, "Daylight"), ["white balance daylight", "daylight balance"]),
            (.change(.whiteBalance, "Shade"), ["white balance shade"]),
            (.change(.whiteBalance, "Cloudy"), ["white balance cloudy"]),
            (.change(.whiteBalance, "Tungsten"), ["white balance tungsten"]),
            (.change(.whiteBalance, "Flash"), ["white balance flash"]),
            (.change(.whiteBalance, "Auto"), ["white balance auto", "auto white balance"]),
            (.change(.iso, "Auto"), ["iso auto", "auto iso"]),
        ]
        var all = table.flatMap { command, texts in texts.map { ($0.split(separator: " ").map(String.init), command) } }
        for color in PhotoMarks.Color.allCases {
            for lead in [[], ["label"], ["mark", "it"], ["mark", "that"], ["color"], ["label", "it"]] { all.append((lead + [color.rawValue], .act(.color(color)))) }
        }
        // Longer first, so that "next set" is not taken for "next".
        return all.sorted { $0.0.count > $1.0.count }.map { (words: $0.0, command: $0.1) }
    }()

    /// Words that say nothing here.
    private static let fillers: Set<String> = ["please", "and", "then", "okay", "ok", "now", "um", "uh", "the", "so", "thanks", "also", "go", "to", "set"]

    private static let settings: [(words: [String], setting: CameraSetting)] = [
        (["shutter", "speed"], .shutterSpeed), (["exposure", "compensation"], .exposureCompensation), (["aperture"], .aperture), (["f", "stop"], .aperture), (["f"], .aperture),
        (["shutter"], .shutterSpeed), (["iso"], .iso), (["i", "s", "o"], .iso), (["compensation"], .exposureCompensation), (["kelvin"], .kelvin), (["color", "temperature"], .kelvin),
    ]

    /// What the words mean, or nil if any part of them is something else: half understood is not understood.
    /// - Parameter isAddressed: whether it was surely meant for the app. Then "next set, lipstick" names the set, too.
    public static func read(_ text: String, isAddressed: Bool = false) -> [SpokenCommand]? {
        let words = words(in: text)
        // Nobody gives a camera twenty orders in a breath.
        guard !words.isEmpty, words.count <= 24 else { return nil }
        var dead: Set<Int> = []
        if let commands = read(words[...], &dead), !commands.isEmpty { return commands }
        guard isAddressed, let start = newSet.first(where: words.starts(with:)) else { return nil }
        let name = words.dropFirst(start.count).drop { fillers.contains($0) }
        // A long rest is a sentence that was misheard, and no name.
        return (1...3).contains(name.count) && !name.contains(where: orders.contains) ? [.nextSet(named(name))] : nil
    }

    private static func named(_ words: ArraySlice<String>) -> String {
        let name = words.joined(separator: " ")
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    private static let newSet = [["start", "a", "new", "set"], ["start", "new", "set"], ["next", "set"], ["new", "set"], ["next", "look"], ["new", "look"]]
    /// Words that belong to other commands. With them, it was more likely a command that was misheard than a name.
    private static let orders: Set<String> = Set(phrases.flatMap(\.words)).union(["stop", "stops", "stars", "star", "iso", "aperture", "shutter", "kelvin", "guys", "everyone", "everybody"]).subtracting(PhotoMarks.Color.allCases.map(\.rawValue))

    /// What was said after the name, once for each time it was said. Nil if it was not said; an empty text if nothing came after it yet.
    public static func orders(in text: String, after name: String) -> [String]? {
        let words = words(in: text), name = Self.words(in: name)
        guard !name.isEmpty, words.count >= name.count else { return nil }
        let calls = (0...(words.count - name.count)).filter { zip(words[$0...], name).allSatisfy(sounds) }
        // The last time counts: "the camera is here. Camera, shoot."
        guard let last = calls.last else { return nil }
        var orders = [words[(last + name.count)...].joined(separator: " ")]
        // Before it, only what is a command for sure: "Camera, next set. Camera, two stops down."
        for (call, next) in zip(calls, calls.dropFirst()).reversed() {
            guard call + name.count < next, call == 0 || !["the", "a", "my", "your", "this", "that"].contains(words[call - 1]) else { break }
            // "... and, hey camera, shoot"
            let said = words[(call + name.count)..<next].reversed().drop { ["hey", "and", "then", "okay", "ok", "so", "now", "um", "uh"].contains($0) }
            let order = said.reversed().joined(separator: " ")
            guard read(order, isAddressed: true) != nil else { break }
            orders.insert(order, at: 0)
        }
        return orders
    }

    /// "Cameras" and "Kamera" were meant as "Camera". Shorter words have too many others next to them.
    private static func sounds(_ word: String, like name: String) -> Bool {
        let word = word.hasSuffix("'s") ? String(word.dropLast(2)) : word
        if word == name { return true }
        guard name.count >= 5, abs(word.count - name.count) <= 1 else { return false }
        let same = zip(word, name).prefix { $0 == $1 }.count, heard = word.dropFirst(same), wanted = name.dropFirst(same)
        // One letter more, less, or another one.
        return heard.dropFirst() == wanted || heard == wanted.dropFirst() || heard.dropFirst() == wanted.dropFirst()
    }

    private static func read(_ words: ArraySlice<String>, _ dead: inout Set<Int>) -> [SpokenCommand]? {
        guard let first = words.first else { return [] }
        guard !dead.contains(words.startIndex) else { return nil }
        for (command, count) in choices(words) {
            if let rest = read(words.dropFirst(count), &dead) { return [command] + rest }
        }
        if fillers.contains(first), let rest = read(words.dropFirst(), &dead) { return rest }
        dead.insert(words.startIndex)
        return nil
    }

    /// Everything the start of the words can mean, the most likely first.
    private static func choices(_ words: ArraySlice<String>) -> [(SpokenCommand, Int)] {
        var choices: [(SpokenCommand, Int)] = []
        if let set = set(words) { choices += set }
        if let light = light(words) { choices.append(light) }
        if let stars = stars(words) { choices.append(stars) }
        choices += phrases.filter { words.starts(with: $0.words) }.map { ($0.command, $0.words.count) }
        return choices
    }

    /// "next set", "new set called blue cups": a name goes on to the end.
    private static func set(_ words: ArraySlice<String>) -> [(SpokenCommand, Int)]? {
        let words = Array(words)
        guard let start = newSet.first(where: words.starts(with:)) else { return nil }
        if words.count > start.count + 1, ["called", "named"].contains(words[start.count]) { return [(.nextSet(named(words[(start.count + 1)...])), words.count)] }
        return [(.nextSet(nil), start.count)]
    }

    private static func stars(_ words: ArraySlice<String>) -> (SpokenCommand, Int)? {
        let lead = ["give it", "mark it", "rate it"].map { $0.split(separator: " ").map(String.init) }.first { words.starts(with: $0) }?.count ?? 0
        let rest = words.dropFirst(lead)
        guard let number = SpokenNumber(heard(rest)), !number.isPart, (1...5).contains(number.value), number.value == number.value.rounded(),
              ["star", "stars"].contains(rest.dropFirst(number.words).first ?? "") else { return nil }
        return (.act(.stars(Int(number.value))), lead + number.words + 1)
    }

    /// "two stops down", "aperture a third of a stop up", "f 5.6", "one two-fiftieth", "open up one stop", "5600 kelvin"
    private static func light(_ words: ArraySlice<String>) -> (SpokenCommand, Int)? {
        var rest = words, setting: CameraSetting?
        if let named = settings.first(where: { rest.starts(with: $0.words) }) {
            setting = named.setting
            rest = rest.dropFirst(named.words.count)
        } else if let first = rest.first, first.hasPrefix("f"), let value = SpokenNumber([first.dropFirst().replacingOccurrences(of: "/", with: "")]), value.words == 1 {
            // "f8", "f/5.6"
            return (.change(.aperture, text(value, .aperture)), 1)
        }
        // "open up one stop", "close down two stops", "stop down half a stop"
        for (lead, sign) in [(["open", "up"], 1.0), (["close", "down"], -1), (["stop", "down"], -1), (["up"], 1), (["down"], -1)] where rest.starts(with: lead) {
            if let (amount, count) = stops(rest.dropFirst(lead.count)) {
                let named = lead.count == 2 ? setting ?? .aperture : setting
                return (.stops(named, sign * amount), words.count - rest.count + lead.count + count)
            }
        }
        if let (amount, count) = stops(rest) {
            let after = rest.dropFirst(count)
            let signs: [String: Double] = ["up": 1, "brighter": 1, "more": 1, "lighter": 1, "slower": 1, "over": 1, "down": -1, "darker": -1, "less": -1, "faster": -1, "under": -1]
            guard let word = after.first, let sign = signs[word] else { return nil }
            let named = setting ?? (word == "faster" || word == "slower" ? .shutterSpeed : nil)
            return (.stops(named, sign * amount), words.count - rest.count + count + 1)
        }
        if ["to", "at", "of"].contains(rest.first ?? "") { rest = rest.dropFirst() }
        var isMinus = false
        if ["minus", "plus"].contains(rest.first ?? "") {
            isMinus = rest.first == "minus"
            rest = rest.dropFirst()
        }
        // "f eight" is often written as "F H".
        if setting == .aperture, rest.first == "h" { rest = (["8"] + rest.dropFirst())[...] }
        guard var number = SpokenNumber(rest) else { return nil }
        rest = rest.dropFirst(number.words)
        if rest.first == "kelvin" || rest.first == "k", setting == nil || setting == .kelvin { return (.change(.kelvin, text(number, .kelvin)), words.count - rest.count + 1) }
        if rest.starts(with: ["of", "a", "second"]) { rest = rest.dropFirst(3) } else if ["second", "seconds"].contains(rest.first ?? "") {
            if !number.isPart { return setting ?? .shutterSpeed == .shutterSpeed ? (.change(.shutterSpeed, text(number, .kelvin) + "s"), words.count - rest.count + 1) : nil }
            rest = rest.dropFirst()
        }
        // A part of a second needs no other word: "one two-fiftieth".
        guard let named = setting ?? (number.isPart && number.value < 0.5 ? .shutterSpeed : nil) else { return nil }
        if isMinus { number.value = -number.value }
        return (.change(named, text(number, named)), words.count - rest.count)
    }

    /// "two stops", "a third of a stop", "one and a half stops", "half a stop"
    private static func stops(_ all: ArraySlice<String>) -> (Double, Int)? {
        var words = heard(all)
        // The Mac writes "a 3rd of a stop", and some voices say "stock".
        for (place, word) in zip(words.indices, words) {
            switch word {
            case "3rd": words[place] = "third"
            case "stock": words[place] = "stop"
            case "stocks": words[place] = "stops"
            default: break
            }
        }
        var rest = words, amount = 0.0
        if rest.starts(with: ["a", "stop"]) { return (1, 2) }
        if let number = SpokenNumber(rest) {
            amount = number.value
            rest = rest.dropFirst(number.words)
            if rest.first == "and" { rest = rest.dropFirst() }
        }
        let parts: [([String], Double)] = [(["a", "half"], 0.5), (["half", "a"], 0.5), (["half"], 0.5), (["a", "third"], 1.0 / 3), (["one", "third"], 1.0 / 3), (["two", "thirds"], 2.0 / 3), (["1/3"], 1.0 / 3), (["2/3"], 2.0 / 3), (["1/2"], 0.5)]
        if let part = parts.first(where: { rest.starts(with: $0.0) }) {
            amount += part.1
            rest = rest.dropFirst(part.0.count)
        }
        if rest.starts(with: ["of", "a"]) { rest = rest.dropFirst(2) }
        guard amount > 0, amount <= 10, ["stop", "stops"].contains(rest.first ?? "") else { return nil }
        return (amount, words.count - rest.count + 1)
    }

    /// "To stops" and "for stars" are how a Mac may write it down.
    private static func heard(_ words: ArraySlice<String>) -> ArraySlice<String> {
        guard let first = words.first, let number = ["to": "two", "too": "two", "for": "four", "won": "one"][first] else { return words }
        return ([number] + words.dropFirst())[...]
    }

    private static func text(_ number: SpokenNumber, _ setting: CameraSetting) -> String {
        if number.isPart, number.value > 0, setting == .shutterSpeed { return "1/\(Int((1 / number.value).rounded()))" }
        let rounded = (number.value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    /// What the Mac runs together.
    private static let run = ["stopup": ["stop", "up"], "stopdown": ["stop", "down"], "stopsup": ["stops", "up"], "stopsdown": ["stops", "down"], "fh": ["f8"]]

    /// Lower case, without marks between sentences. "f/2.8" and "1/250" stay whole.
    private static func words(in text: String) -> [String] {
        let plain = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2013}", with: "-")
            .replacingOccurrences(of: "½", with: " 1/2").replacingOccurrences(of: "⅓", with: " 1/3").replacingOccurrences(of: "⅔", with: " 2/3")
        let words: [String] = plain.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?\"'()-\u{2026}")) }
            .filter { !$0.isEmpty }
        return words.flatMap { word -> [String] in
            if let apart = run[word] { return apart }
            // "two-stop" and "f-stop" are two words here; numbers such as "twenty-five" stay one.
            return word.contains("-") && word.contains("stop") ? word.split(separator: "-").map(String.init) : [word]
        }
    }

    // MARK: What it says back

    /// "2 stops darker"
    public var words: String {
        switch self {
        case .shoot: "Photo"
        case .focus: "Focus"
        case .nextSet(let name): name.map { "Set \u{201C}\($0)\u{201D}" } ?? "Next set"
        case .stops(let setting, let stops): "\(setting.map { Self.name($0) + " " } ?? "")\(SetCheck.stops(abs(stops))) \(stops > 0 ? "brighter" : "darker")"
        case .change(let setting, let value): "\(Self.name(setting)) \(setting == .aperture && value.first?.isNumber == true ? "f/" : "")\(value)"
        case .act(let action): action.title
        case .latest: "Latest photo"
        case .undo: "Undo"
        case .makeReference: "Reference"
        case .findFlaws: "Find flaws"
        case .showLiveView: "Live view"
        case .showPhotos: "Library"
        case .stopListening: "Stopped listening"
        }
    }

    private static func name(_ setting: CameraSetting) -> String {
        switch setting {
        case .shutterSpeed: "Shutter"
        case .aperture: "Aperture"
        case .iso: "ISO"
        case .exposureCompensation: "Compensation"
        case .kelvin: "Kelvin"
        case .whiteBalance: "White balance"
        default: setting.rawValue.capitalized
        }
    }
}

/// Names a set after the one before it: "Cups" is followed by "Cups 2", "Look 3" by "Look 4".
public enum NextSet {
    public static func name(after current: String, existing: [String]) -> String {
        let current = current.trimmingCharacters(in: .whitespaces)
        var stem = current.isEmpty ? "Set" : current, number = 1
        if let last = current.split(separator: " ").last, let value = Int(last), value > 0, value < 10_000 {
            number = value
            stem = String(current.dropLast(last.count)).trimmingCharacters(in: .whitespaces)
        }
        if stem.isEmpty { stem = "Set" }
        let taken = Set(existing.map { $0.lowercased() })
        repeat { number += 1 } while taken.contains("\(stem) \(number)".lowercased())
        return "\(stem) \(number)"
    }
}
