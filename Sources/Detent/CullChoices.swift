import Foundation
import Library
import LiveTools

/// How photos are looked at and judged, kept between launches.
struct CullChoices: Codable, Equatable {
    /// What is written over the photo.
    enum Info: String, Codable, CaseIterable { case none = "Nothing", name = "Name", exposure = "Name and Exposure" }

    /// Whether P, X, the stars and the colors go on to the next photo. Off, so that a photo can get stars and a color.
    var movesOn = false
    /// The longest pause inside a group, in seconds. Nil puts every photo on its own.
    var pause: Double? = 1
    var showsSuggestions = true
    var showsCloseUps = true
    var showsFocusPoints = false
    var showsBar = true
    var info = Info.exposure
    /// What helps to judge a photo. All of it is off at first, and costs no time until it is asked for.
    var showsTones = false
    var showsHighlights = false
    var showsShadows = false
    var limits = ToneLimits()
    /// The overlay set of the live view, on photos that have been taken.
    var showsGuides = false
    var showsDetails = false

    init() {}

    /// Choices saved by an older version lack the newer ones, which then keep their defaults.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ standard: Value) -> Value {
            (try? saved.decodeIfPresent(Value.self, forKey: key)) ?? standard
        }
        movesOn = read(.movesOn, movesOn)
        // Saved as null for "never", which is not the same as missing.
        if saved.contains(.pause) { pause = try? saved.decode(Double.self, forKey: .pause) }
        showsSuggestions = read(.showsSuggestions, showsSuggestions)
        showsCloseUps = read(.showsCloseUps, showsCloseUps)
        showsFocusPoints = read(.showsFocusPoints, showsFocusPoints)
        showsBar = read(.showsBar, showsBar)
        info = read(.info, info)
        showsTones = read(.showsTones, showsTones)
        showsHighlights = read(.showsHighlights, showsHighlights)
        showsShadows = read(.showsShadows, showsShadows)
        limits = read(.limits, limits)
        showsGuides = read(.showsGuides, showsGuides)
        showsDetails = read(.showsDetails, showsDetails)
    }

    func encode(to encoder: Encoder) throws {
        var saved = encoder.container(keyedBy: CodingKeys.self)
        try saved.encode(movesOn, forKey: .movesOn)
        try saved.encode(pause, forKey: .pause)
        try saved.encode(showsSuggestions, forKey: .showsSuggestions)
        try saved.encode(showsCloseUps, forKey: .showsCloseUps)
        try saved.encode(showsFocusPoints, forKey: .showsFocusPoints)
        try saved.encode(showsBar, forKey: .showsBar)
        try saved.encode(info, forKey: .info)
        try saved.encode(showsTones, forKey: .showsTones)
        try saved.encode(showsHighlights, forKey: .showsHighlights)
        try saved.encode(showsShadows, forKey: .showsShadows)
        try saved.encode(limits, forKey: .limits)
        try saved.encode(showsGuides, forKey: .showsGuides)
        try saved.encode(showsDetails, forKey: .showsDetails)
    }

    private enum CodingKeys: String, CodingKey {
        // Under a name of its own, because it was on at first, and older versions saved that without anyone choosing it.
        case movesOn = "autoAdvances"
        case pause, showsSuggestions, showsCloseUps, showsFocusPoints, showsBar, info
        case showsTones, showsHighlights, showsShadows, limits, showsGuides, showsDetails
    }

    /// Nothing to paint while both warnings are off.
    var paint: PhotoMeter.Paint? {
        showsHighlights || showsShadows ? PhotoMeter.Paint(limits: limits, highlights: showsHighlights, shadows: showsShadows) : nil
    }

    static func title(ofPause pause: Double?) -> String {
        guard let pause else { return "Off" }
        return pause < 1 ? "Half a Second" : pause == 1 ? "1 Second" : "\(Int(pause)) Seconds"
    }
}

@MainActor
extension PhotoDesk {
    func follow(_ choices: CullChoices) {
        movesOn = choices.movesOn
        pause = choices.pause
        looksForProblems = choices.showsSuggestions
    }
}
