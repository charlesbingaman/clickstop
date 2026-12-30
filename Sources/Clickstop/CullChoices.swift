import Foundation
import Library
import LiveTools
import Words

/// How photos are looked at and judged, kept between launches.
struct CullChoices: Codable, Equatable {
    /// What is written over the photo.
    enum Info: String, Codable, CaseIterable { case none = "Nothing", name = "Name", exposure = "Name and Exposure" }

    /// Whether P, X, the stars and the colors go on to the next photo. Off, so that a photo can get stars and a color.
    var movesOn = false
    /// The longest pause inside a group, in seconds. Nil puts every photo on its own.
    var pause: Double? = 1
    var showsSuggestions = true
    /// The column beside the photo. Closing it keeps what is in it, and asking for one part opens it again.
    var showsColumn = true
    private var hasCloseUps = true, hasTones = true, hasDetails = true, hasAdjusting = true
    var showsCloseUps: Bool { get { showsColumn && hasCloseUps } set { show(\.hasCloseUps, newValue) } }
    var showsTones: Bool { get { showsColumn && hasTones } set { show(\.hasTones, newValue) } }
    var showsDetails: Bool { get { showsColumn && hasDetails } set { show(\.hasDetails, newValue) } }
    /// Exposure, white balance and crop.
    var showsAdjusting: Bool { get { showsColumn && hasAdjusting } set { show(\.hasAdjusting, newValue) } }
    var showsFocusPoints = false
    var showsBar = true
    var info = Info.exposure
    /// What is painted on the photo is off at first, and costs no time until it is asked for.
    var showsHighlights = false
    var showsShadows = false
    var limits = ToneLimits()
    /// The grid lines of the live view, on photos that have been taken.
    var showsGuides = false

    init() {}

    private mutating func show(_ part: WritableKeyPath<CullChoices, Bool>, _ isOn: Bool) {
        self[keyPath: part] = isOn
        if isOn { showsColumn = true }
    }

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
        showsColumn = read(.showsColumn, showsColumn)
        hasCloseUps = read(.hasCloseUps, hasCloseUps)
        hasTones = read(.hasTones, hasTones)
        hasDetails = read(.hasDetails, hasDetails)
        hasAdjusting = read(.hasAdjusting, hasAdjusting)
        showsFocusPoints = read(.showsFocusPoints, showsFocusPoints)
        showsBar = read(.showsBar, showsBar)
        info = read(.info, info)
        showsHighlights = read(.showsHighlights, showsHighlights)
        showsShadows = read(.showsShadows, showsShadows)
        limits = read(.limits, limits)
        showsGuides = read(.showsGuides, showsGuides)
    }

    func encode(to encoder: Encoder) throws {
        var saved = encoder.container(keyedBy: CodingKeys.self)
        try saved.encode(movesOn, forKey: .movesOn)
        try saved.encode(pause, forKey: .pause)
        try saved.encode(showsSuggestions, forKey: .showsSuggestions)
        try saved.encode(showsColumn, forKey: .showsColumn)
        try saved.encode(hasCloseUps, forKey: .hasCloseUps)
        try saved.encode(hasTones, forKey: .hasTones)
        try saved.encode(hasDetails, forKey: .hasDetails)
        try saved.encode(hasAdjusting, forKey: .hasAdjusting)
        try saved.encode(showsFocusPoints, forKey: .showsFocusPoints)
        try saved.encode(showsBar, forKey: .showsBar)
        try saved.encode(info, forKey: .info)
        try saved.encode(showsHighlights, forKey: .showsHighlights)
        try saved.encode(showsShadows, forKey: .showsShadows)
        try saved.encode(limits, forKey: .limits)
        try saved.encode(showsGuides, forKey: .showsGuides)
    }

    private enum CodingKeys: String, CodingKey {
        // Under names of their own, because they stood the other way at first, and older versions saved that without anyone choosing it.
        case movesOn = "autoAdvances", hasTones = "histogram", hasDetails = "photoInfo"
        case hasCloseUps = "showsCloseUps", hasAdjusting = "adjusts"
        case pause, showsSuggestions, showsColumn, showsFocusPoints, showsBar, info
        case showsHighlights, showsShadows, limits, showsGuides
    }

    /// Nothing to paint while both warnings are off.
    var paint: PhotoMeter.Paint? {
        showsHighlights || showsShadows ? PhotoMeter.Paint(limits: limits, highlights: showsHighlights, shadows: showsShadows) : nil
    }

    static func title(ofPause pause: Double?) -> String {
        guard let pause else { return loc("Off") }
        return pause < 1 ? loc("Half a Second") : pause == 1 ? loc("1 Second") : loc("\(Int(pause)) Seconds")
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
