import Foundation
import Words

/// What is changed on a photo that was already taken, and not on the camera.
public enum PhotoEdit: Hashable, Sendable {
    public enum Part: String, CaseIterable, Sendable { case exposure, temperature, tint, crop }

    /// In stops.
    case exposure(Double), exposureBy(Double)
    /// In kelvin, for a RAW.
    case kelvin(Double), kelvinBy(Double)
    /// In steps, as with the keys. Less than none is cooler, or greener.
    case warmerBy(Int), magentaBy(Int)
    case tint(Double)
    /// Width by height. Opens the crop with this shape.
    case crop(Double, Double)
    /// Nothing named is all of it.
    case reset([Part])

    var words: String {
        func signed(_ value: Double, _ digits: Int) -> String { (value > 0 ? "+" : value < 0 ? "\u{2212}" : "") + String(format: "%.\(digits)f", abs(value)) }
        switch self {
        case .exposure(let stops): return loc("Photo exposure \(signed(stops, 2))")
        case .exposureBy(let stops):
            let size = abs(stops), whole = Int(size + 0.01), rest = (size - Double(whole)) * 3
            let part = abs(rest - rest.rounded()) < 0.05 ? [1: "\u{2153}", 2: "\u{2154}"][Int(rest.rounded())] : nil
            let name = part.map { whole == 0 ? $0 : "\(whole)\($0)" } ?? (abs(size - size.rounded()) < 0.02 ? "\(Int(size.rounded()))" : String(format: "%.2f", size))
            return size > 1.01 ? stops < 0 ? loc("Photo \(name) stops darker") : loc("Photo \(name) stops brighter") : stops < 0 ? loc("Photo \(name) stop darker") : loc("Photo \(name) stop brighter")
        case .kelvin(let kelvin): return loc("Photo temperature \(Int(kelvin)) K")
        case .kelvinBy(let kelvin): return kelvin < 0 ? loc("Photo \(Int(abs(kelvin))) K cooler") : loc("Photo \(Int(abs(kelvin))) K warmer")
        case .warmerBy(let steps): return loc(key: "Photo \(abs(steps) > 5 ? "much " : abs(steps) < 3 ? "a bit " : "")\(steps < 0 ? "cooler" : "warmer")")
        case .magentaBy(let steps): return steps < 0 ? loc("Photo greener") : loc("Photo more magenta")
        case .tint(let tint): return loc("Photo tint \(signed(tint, 0))")
        case .crop(let width, let height): return width == 0 ? loc("Crop photo in its own shape") : loc("Crop photo to \(width.formatted()):\(height.formatted())")
        case .reset(let parts):
            if parts.isEmpty { return loc("Reset photo to how it was taken") }
            return parts == [.crop] ? loc("Remove photo\u{2019}s crop") : loc("Reset photo\u{2019}s \(parts == [.temperature, .tint] ? loc("white balance") : both(parts.map { loc(key: $0.rawValue) }))")
        }
    }

    var symbol: String {
        switch self {
        case .exposure, .exposureBy: "sun.max"
        case .kelvin, .kelvinBy, .warmerBy: "thermometer.medium"
        case .magentaBy, .tint: "drop"
        case .crop: "crop"
        case .reset: "arrow.counterclockwise"
        }
    }
}

/// Reads "a stop brighter", "5600 kelvin", "tint +10" and "crop to 4x5" for a photo. Every word must fit, or it is for something else.
enum PhotoWords {
    private static let photo = #"\b(?:photo|picture|image|raw)(?:['\u2019]s)?\b"#
    private static let small = #"\b(?:it's|photo's|picture's|image's|please|the|a|an|make|this|that|it|its|is|set|change|to|by|of|look|photo|picture|image|raw|and|with|give|bring|push|pull|adjust|some|on)\b"#
    private static let numbers = [("one and a half", "1.5"), ("one and a third", "1 1/3"), ("one and two thirds", "1 2/3"), ("half", "1/2"), ("two[- ]thirds", "2/3"), ("(?:one |a )?third", "1/3"), ("one", "1"), ("two", "2"), ("three", "3"), ("four", "4"), ("five", "5"), ("minus", "-"), ("plus", "+")]

    /// - Parameter isOnShow: whether a photo is large on screen. Otherwise it has to be named, because the camera has an exposure, too.
    static func read(_ text: String, isOnShow: Bool) -> PhotoEdit? {
        var text = text.lowercased().replacingOccurrences(of: "\u{2212}", with: "-").replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .!,"))
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        // The camera is said to be meant, or photos that are not taken yet, or something is refused.
        guard !has(#"\b(?:camera|compensation|take|shoot|don't|dont|not|never|live|lines?)\b"#), isOnShow || has(photo) || has(#"\btint\b"#) else { return nil }
        for (word, number) in numbers { text = text.replacingOccurrences(of: "\\b\(word)\\b", with: number, options: .regularExpression) }
        text = text.replacingOccurrences(of: #"(?<=\d),(?=\d{3}\b)"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: small, with: " ", options: .regularExpression).split(separator: " ").joined(separator: " ")
        return light(text) ?? color(text) ?? shape(text) ?? start(text, isNamed: !text.isEmpty)
    }

    private static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: "^(?:\(pattern))$"), let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    /// "1.5", "1 1/3", "- 2/3"
    private static func number(_ text: String) -> Double? {
        let parts = text.filter { !"+- ".contains($0) || $0 == " " }.replacingOccurrences(of: ",", with: ".").split(separator: " ")
        guard !parts.isEmpty else { return nil }
        var sum = 0.0
        for part in parts {
            let halves = part.split(separator: "/").compactMap { Double($0) }
            guard let first = halves.first else { return nil }
            sum += halves.count == 2 && halves[1] > 0 ? first / halves[1] : first
        }
        return text.contains("-") ? -sum : sum
    }

    private static let amount = #"([+-]? ?(?:\d+ \d/\d|\d/\d|\d+(?:[.,]\d+)?))"#
    private static let stops = #" ?(?:stops?|ev)?"#
    private static let little = #"(?:(much|lot|far|way|bit|little|slightly|tad|touch) )?"#

    private static func size(_ word: String) -> Int { ["much", "lot", "far", "way"].contains(word) ? 2 : word.isEmpty ? 1 : 0 }

    private static func light(_ text: String) -> PhotoEdit? {
        let brighter = #"(brighter|lighter|darker|brighten|lighten|darken)"#
        func way(_ word: String) -> Double { word.hasPrefix("dark") ? -1 : 1 }
        if let found = groups("\(amount)\(stops) \(brighter)", text), let stops = number(found[1]) { return bounded(way(found[2]) * abs(stops)) }
        if let found = groups("\(brighter) \(amount)\(stops)", text), let stops = number(found[2]) { return bounded(way(found[1]) * abs(stops)) }
        if let found = groups("stop \(brighter)|\(brighter) stop", text) { return .exposureBy(way(found[1] + found[2])) }
        if let found = groups("\(little)\(brighter)(?: \(little.replacingOccurrences(of: " )?", with: ")")))?", text) { return .exposureBy(way(found[2]) * [1.0 / 3, 1.0 / 3, 1][size(found[1] + found[3])]) }
        if let found = groups("too (dark|bright|light)|(?:under|over)-?exposed", text) { return .exposureBy(found[1] == "dark" || text.hasPrefix("under") ? 2.0 / 3 : -2.0 / 3) }
        if let found = groups("exposure (up|down)(?: \(amount)\(stops)| stop)?", text) {
            let stops = found[2].isEmpty ? text.hasSuffix("stop") ? 1 : 1.0 / 3 : abs(number(found[2]) ?? 1)
            return bounded(found[1] == "up" ? stops : -stops)
        }
        if let found = groups("(?:exposure|brightness|ev) \(amount)\(stops)", text), let stops = number(found[1]), abs(stops) <= 5 { return .exposure(stops) }
        return nil
    }

    private static func bounded(_ stops: Double) -> PhotoEdit? { stops != 0 && abs(stops) <= 10 ? .exposureBy(stops) : nil }

    private static func color(_ text: String) -> PhotoEdit? {
        let name = "(?:white balance|wb|color temperature|colour temperature|color temp|temperature|temp|kelvin)"
        if let found = groups("\(name) (\\d{4,5}) ?(?:k|kelvin)?|(\\d{4,5}) ?(?:k|kelvin)", text), let kelvin = Double(found[1] + found[2]), (2000...50_000).contains(kelvin) { return .kelvin(kelvin) }
        if let found = groups("(\\d{2,4}) ?(?:k|kelvin) (warmer|cooler|colder)", text), let kelvin = Double(found[1]), kelvin > 0 { return .kelvinBy(found[2] == "warmer" ? kelvin : -kelvin) }
        let steps = [1, 3, 8]
        if let found = groups("\(little)(warmer|cooler|colder|bluer|yellower|warm up|cool down|warm|cool)(?: (bit|little))?", text) { return .warmerBy((["warmer", "yellower", "warm up", "warm"].contains(found[2]) ? 1 : -1) * steps[size(found[1] + found[3])]) }
        if let found = groups("too (warm|yellow|orange|cool|cold|blue)", text) { return .warmerBy(["warm", "yellow", "orange"].contains(found[1]) ? -3 : 3) }
        if let found = groups("tint ([+-]? ?\\d{1,3})", text), let tint = number(found[1]), abs(tint) <= 150 { return .tint(tint) }
        if let found = groups("\(little)(?:(more|less) (magenta|pink|green)|(greener|pinker))|too (green|magenta|pink)", text) {
            let isGreen = found[4] == "greener" || (found[3] == "green") != (found[2] == "less") && !found[3].isEmpty && found[4].isEmpty || ["magenta", "pink"].contains(found[5])
            return .magentaBy((isGreen ? -1 : 1) * [2, 4, 8][size(found[1])])
        }
        return nil
    }

    private static func shape(_ text: String) -> PhotoEdit? {
        if groups("(?:square crop|crop square|crop in square)", text) != nil { return .crop(1, 1) }
        if groups("(?:original|own|same) (?:ratio|shape|aspect ratio)? ?crop|crop (?:original|own|same) (?:ratio|shape|aspect ratio)", text) != nil { return .crop(0, 0) }
        let ratio = #"(\d{1,2}(?:\.\d+)?) ?(?::|x|/) ?(\d{1,2}(?:\.\d+)?)"#
        // "By" is a small word elsewhere, and gone here: "crop 4 by 5".
        guard let found = groups("crop(?: in)? \(ratio)|\(ratio) crop|crop (\\d{1,2}) (\\d{1,2})|(\\d{1,2}) (\\d{1,2}) crop", text) else { return nil }
        guard let width = Double(found[1] + found[3] + found[5] + found[7]), let height = Double(found[2] + found[4] + found[6] + found[8]), width > 0, height > 0, (0.2...5).contains(width / height) else { return nil }
        return .crop(width, height)
    }

    private static func start(_ text: String, isNamed: Bool) -> PhotoEdit? {
        if groups("no crop|uncrop|(?:remove|reset|undo|clear|delete) crop(?:ping)?|crop off", text) != nil { return .reset([.crop]) }
        if groups("(?:reset|undo) (?:white balance|wb|color|colors)|(?:white balance|wb) as shot|as shot(?: white balance)?", text) != nil { return .reset([.temperature, .tint]) }
        if let found = groups("reset (exposure|temperature|temp|tint)", text) { return .reset([found[1] == "temp" ? .temperature : PhotoEdit.Part(rawValue: found[1]) ?? .exposure]) }
        return groups("reset(?: (?:all|everything|adjustments?|edits?|changes?|all adjustments|all edits|all changes))?|(?:remove|undo|clear|delete) (?:all )?(?:adjustments?|edits?|changes?)", text) != nil ? .reset([]) : nil
    }
}
