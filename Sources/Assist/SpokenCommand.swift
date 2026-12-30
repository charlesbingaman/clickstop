import Cameras
import Foundation
import Words
import Shoots

/// Something the photographer said to the app. It is understood here, without asking any service.
public enum SpokenCommand: Equatable, Sendable {
    case shoot, focus
    /// Starts or ends a movie.
    case record(Bool)
    /// Nil if no name was said.
    case nextSet(String?)
    /// More is brighter. Nil if no setting was named.
    case stops(CameraSetting?, Double)
    /// As it would be typed into the dial: "5.6", "1/250", "Daylight".
    case change(CameraSetting, String)
    /// Marks, and going from photo to photo.
    case act(MarkAction)
    /// Out of the zoom or the comparison.
    case leave(MarkAction)
    case latest, undo
    case makeReference, findFlaws
    case showLiveView, showPhotos
    /// More kelvin make the photo warmer.
    case warmth(Double)
    /// Ends what is being said and carried out.
    case halt
    /// No more sounds and words, or words again.
    case beQuiet, speakUp
    case stopListening

    /// Whether it only turns something on the camera.
    public var isSetting: Bool {
        switch self {
        case .change, .stops, .warmth: true
        default: false
        }
    }

    /// Whether it ends something, so that it must never wait.
    public var isStop: Bool { [.halt, .beQuiet, .stopListening].contains(self) }

    /// The word before a command, so that talk on the set is left alone.
    public static let usualName = "Camera"

    /// What someone can say, for the list in the app.
    public static let examples: [(title: String, phrases: [String])] = [
        ("Several at once", ["f2.8, ISO 400, 1/100th of a second", "Manual mode, f8 and take a photo", "Next set called blue cups, two stops down"]),
        ("In your words", ["Too dark, open up a stop and grab one", "Blur the background a bit more", "That\u{2019}s too noisy", "Put these two next to each other"]),
        ("Shooting", ["Take a photo", "Take three photos", "Focus", "Start recording", "Next set", "Next set called blue cups"]),
        ("Light", ["A stop brighter", "A bit darker", "Two stops down", "Open up a third of a stop", "Wide open", "Raise the ISO to 800", "Faster shutter", "Half a second", "ISO auto", "Aperture priority"]),
        ("Color", ["5600 kelvin", "A bit warmer", "White balance daylight"]),
        ("Marks", ["Mark that one", "Reject", "Four stars", "Red", "Clear marks", "Undo"]),
        ("Photos", ["Next photo", "Previous photo", "Latest", "Zoom", "Compare", "Live view"]),
        ("Set", ["Use as reference", "Check for dust"]),
        ("Stopping", ["Stop", "Be quiet", "Stop listening"]),
    ]

    /// What the words mean, or nil if any part of them is something else: half understood is not understood.
    /// - Parameter isAddressed: whether it was surely meant for the app. Then "next set, lipstick" names the set, too.
    public static func read(_ text: String, isAddressed: Bool = false) -> [SpokenCommand]? {
        let order = order(text, isAddressed: isAddressed)
        return order.isWhole ? order.commands : nil
    }

    /// What of it can be done, and what is not clear.
    public static func order(_ text: String, isAddressed: Bool = true) -> SpokenOrder { SpokenGrammar(SpokenGrammar.words(in: text), isAddressed: isAddressed).parse() }

    /// What was said after the name, once for each time it was said. Nil if it was not said; an empty text if nothing came after it yet.
    public static func orders(in text: String, after name: String) -> [String]? {
        calls(in: SpokenGrammar.words(in: text), name)?.map { $0.map(\.text).joined(separator: " ") }
    }

    static func calls(in words: [SpokenGrammar.Word], _ name: String) -> [[SpokenGrammar.Word]]? {
        let name = SpokenGrammar.words(in: name).map(\.text)
        guard !name.isEmpty, words.count >= name.count else { return nil }
        let calls = (0...(words.count - name.count)).filter { place in
            if zip(words[place...], name).allSatisfy({ sounds($0.text, like: $1) }) {
                // "The camera is heavy" talks about it, and not to it.
                guard place > 0, ["the", "a", "my", "your", "our", "this", "that", "his", "her", "their", "another", "which"].contains(words[place - 1].text) else { return true }
                return SpokenGrammar(Array(words[(place + name.count)...]), isAddressed: true).parse().isWhole
            }
            // The Mac often writes the name of a person instead, who may also be in the room.
            return name == ["camera"] && words[place].text == "cameron" && SpokenGrammar(Array(words[(place + 1)...]), isAddressed: true).parse().isWhole
        }
        // The last time counts: "the camera is here. Camera, shoot."
        guard let last = calls.last else { return nil }
        var orders = [Array(words[(last + name.count)...])]
        // Before it, only what is a command for sure: "Camera, next set. Camera, two stops down."
        for (call, next) in zip(calls, calls.dropFirst()).reversed() {
            guard call + name.count < next, call == 0 || !["the", "a", "my", "your", "this", "that"].contains(words[call - 1].text) else { break }
            // "... and, hey camera, shoot"
            let said = words[(call + name.count)..<next].reversed().drop { ["hey", "and", "then", "okay", "ok", "so", "now", "um", "uh"].contains($0.text) }
            let order = Array(said.reversed())
            guard SpokenGrammar(order, isAddressed: true).parse().isWhole else { break }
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

    // MARK: What it says back

    /// "2 stops darker"
    public var words: String {
        switch self {
        case .shoot: loc("Photo")
        case .focus: loc("Focus")
        case .record(let isOn): isOn ? loc("Recording") : loc("Recording ended")
        case .nextSet(let name): name.map { loc("Set \u{201C}\($0)\u{201D}") } ?? loc("Next set")
        case .stops(let setting, let stops): (setting.map { Self.name($0) + " " } ?? "") + (stops > 0 ? loc("\(SetCheck.stops(abs(stops))) brighter") : loc("\(SetCheck.stops(abs(stops))) darker"))
        case .change(let setting, let value): "\(Self.name(setting)) \(setting == .aperture && value.first?.isNumber == true ? "f/" : "")\(value)"
        case .act(let action): action.title
        case .leave(let action): action == .zoom ? loc("Whole photo") : loc("Comparison closed")
        case .latest: loc("Latest photo")
        case .undo: loc("Undo")
        case .makeReference: loc("Reference")
        case .findFlaws: loc("Find flaws")
        case .showLiveView: loc("Live view")
        case .showPhotos: loc("Library")
        case .warmth(let kelvin): kelvin > 0 ? loc("Warmer") : loc("Cooler")
        case .halt: loc("Stopped")
        case .beQuiet: loc("Silent from now on")
        case .speakUp: loc("I answer aloud")
        case .stopListening: loc("Stopped listening")
        }
    }

    private static func name(_ setting: CameraSetting) -> String {
        switch setting {
        case .shutterSpeed: loc("Shutter")
        case .aperture: loc("Aperture")
        case .iso: loc("ISO")
        case .exposureCompensation: loc("Compensation")
        case .kelvin: loc("Kelvin")
        case .whiteBalance: loc("White balance")
        case .mode: loc("Mode")
        default: loc(key: setting.rawValue.capitalized)
        }
    }
}

/// What came out of one sentence.
public struct SpokenOrder: Equatable, Sendable {
    public var commands: [SpokenCommand] = []
    /// The words that mean nothing here, in their order.
    public var unclear: [String] = []
    /// How much of what was said is clear, from 0 to 1.
    var share = 0.0
    /// Whether it starts with something clear.
    var beginsWell = false
    /// "Aperture", without the value yet.
    var open: [SpokenGrammar.Word] = []

    /// Whether every word is clear.
    public var isWhole: Bool { !commands.isEmpty && unclear.isEmpty && open.isEmpty }

    /// Whether it was surely an order, though not every word is clear. "Focus is off over there" was only talk.
    public var isWorthDoing: Bool {
        guard !commands.isEmpty else { return false }
        return unclear.isEmpty || beginsWell && (share > 0.5 || commands[0].isStop || commands.allSatisfy(\.isSetting) && unclear.count <= commands.count)
    }
}

/// Names a set after the one before it: "Cups" is followed by "Cups 2", "Look 3" by "Look 4".
public enum NextSet {
    public static func name(after current: String, existing: [String]) -> String {
        let current = current.trimmingCharacters(in: .whitespaces)
        var stem = current.isEmpty ? loc("Set") : current, number = 1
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
