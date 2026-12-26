import Cameras
import Foundation

/// Reads a series from words: "focus stack, front to back, 20 photos", "bracket 5 shots one stop apart",
/// "a photo every 10 seconds for an hour", "take a photo in 10 seconds".
/// Every word has to fit somewhere. What is half understood starts no series.
public enum SeriesWords {
    /// What starts here can follow other orders without a comma: "f8 ISO 100 focus stack".
    static let beginnings: [[String]] = [["focus", "stack"], ["focus", "stacking"], ["stack"], ["bracket"], ["exposure", "bracket"], ["hdr"], ["timelapse"], ["time", "lapse"], ["bulb"], ["long", "exposure"]]

    public static func read(_ text: String) -> SeriesPlan? {
        var reader = Reader(words: SpokenGrammar.words(in: text).map(\.text))
        return reader.plan()
    }

    private struct Reader {
        let words: [String]
        var place = 0

        init(words: [String]) {
            // "10-second timer" and "3-shot bracket" are written together, "twenty-five" is one number.
            self.words = words.flatMap { word -> [String] in
                let parts = word.split(separator: "-").map(String.init)
                return parts.count > 1 && parts[0].first?.isNumber == true ? parts : [word]
            }
        }

        private static let kinds: [([String], SeriesPlan.Shot)] = [
            (["focus", "stack"], .stack), (["focus", "stacking"], .stack), (["focus", "stacked"], .stack), (["stack"], .stack), (["stacking"], .stack), (["focus", "bracket"], .stack), (["focus", "bracketing"], .stack),
            (["exposure", "bracket"], .bracket), (["exposure", "bracketing"], .bracket), (["bracket"], .bracket), (["bracketing"], .bracket), (["bracketed"], .bracket), (["hdr"], .bracket),
            (["bulb"], .bulb), (["long", "exposure"], .bulb),
        ]
        private static let repeats: [[String]] = [["timelapse"], ["time", "lapse"], ["interval"], ["intervals"], ["intervalometer"]]
        private static let photos: Set<String> = ["photo", "photos", "shot", "shots", "picture", "pictures", "frame", "frames", "image", "images", "exposure", "exposures", "slices"]
        private static let fillers: Set<String> = [
            "a", "an", "the", "take", "shoot", "start", "do", "make", "run", "begin", "of", "with", "and", "please", "from", "in", "at", "series", "mode", "each", "me", "i", "want", "to", "my", "using", "then", "set", "up", "for", "by", "now", "single",
        ]
        private static let far: [[String]] = [["front", "to", "back"], ["near", "to", "far"], ["nearest", "to", "farthest"], ["front", "to", "rear"], ["foreground", "to", "background"], ["close", "to", "far"]]
        private static let near: [[String]] = [["back", "to", "front"], ["far", "to", "near"], ["rear", "to", "front"], ["background", "to", "foreground"], ["farthest", "to", "nearest"]]
        private static let endless: [[String]] = [["until", "i", "stop"], ["until", "i", "say", "stop"], ["until", "stopped"], ["until", "i", "stop", "it"], ["without", "end"], ["forever"], ["nonstop"], ["non-stop"], ["endlessly"], ["continuously"]]
        private static let sizes: [String: FocusStep] = ["small": .small, "tiny": .small, "fine": .small, "medium": .medium, "large": .large, "big": .large, "coarse": .large]
        private static let units: [String: Double] = ["second": 1, "seconds": 1, "sec": 1, "secs": 1, "s": 1, "minute": 60, "minutes": 60, "min": 60, "mins": 60, "hour": 3600, "hours": 3600, "h": 3600, "hr": 3600, "hrs": 3600]
        private static let settings: [String: CameraSetting] = ["aperture": .aperture, "iso": .iso, "shutter": .shutterSpeed]

        private mutating func skip(_ some: [[String]]) -> Bool {
            guard let long = some.filter({ words[place...].starts(with: $0) }).map(\.count).max() else { return false }
            place += long
            return true
        }

        private mutating func skip(_ some: Set<String>) -> Bool {
            guard place < words.count, some.contains(words[place]) else { return false }
            place += 1
            return true
        }

        private mutating func number() -> Double? {
            guard place < words.count, let number = SpokenNumber(words[place...]), !number.isPart, number.value >= 0 else { return nil }
            place += number.words
            return number.value
        }

        /// "10 seconds", "half a minute", "an hour", "a minute and a half"
        private mutating func time() -> Double? {
            let start = place
            if skip([["half", "a"], ["half", "an"], ["a", "half"], ["half"]]), place < words.count, let unit = Self.units[words[place]] {
                place += 1
                return unit / 2
            }
            place = start
            var amount = 1.0
            if !skip(["a", "an"]) { amount = number() ?? 1 }
            let hasHalf = place > start && skip([["and", "a", "half"]])
            guard place < words.count, let unit = Self.units[words[place]] else {
                place = start
                return nil
            }
            place += 1
            return (amount + (hasHalf || skip([["and", "a", "half"]]) ? 0.5 : 0)) * unit
        }

        /// "one stop", "2 ev", "a third of a stop", "1/3 stop"
        private mutating func stops() -> Double? {
            let start = place, parts: [([String], Double)] = [(["a", "third", "of", "a"], 1.0 / 3), (["third", "of", "a"], 1.0 / 3), (["1/3"], 1.0 / 3), (["two", "thirds", "of", "a"], 2.0 / 3), (["2/3"], 2.0 / 3), (["half", "a"], 0.5), (["1/2"], 0.5), (["a", "half"], 0.5), (["half"], 0.5), (["one", "and", "a", "half"], 1.5)]
            var amount: Double?
            if let part = parts.filter({ words[place...].starts(with: $0.0) }).max(by: { $0.0.count < $1.0.count }) {
                place += part.0.count
                amount = part.1
            } else if skip(["a", "full"]) { amount = 1 } else { amount = number() }
            _ = skip(["full"])
            if let amount, skip(["stop", "stops", "ev", "evs"]) { return amount }
            place = start
            return nil
        }

        mutating func plan() -> SeriesPlan? {
            guard !words.isEmpty, words.count <= 32 else { return nil }
            var plan = SeriesPlan(), kind: SeriesPlan.Shot?, count: Int?, times: Int?, every: Double?, length: Double?, delay: Double?, bare: Int?
            var isRepeated = false, isEndless = false, isOnePhoto = false, direction: FocusDirection?, step: FocusStep?, spacing: Int?, stops: Double?, isAround = false, setting: CameraSetting?
            var last = -1
            while place < words.count {
                guard place > last else { return nil }
                last = place
                if skip(Self.far) { direction = .far; continue }
                if skip(Self.near) { direction = .near; continue }
                if skip(Self.endless) { isEndless = true; continue }
                if let setting = Self.settings[words[place]], place + 1 < words.count, words[place + 1].hasPrefix("bracket") { kind = .bracket; plan.bracketSetting = setting; place += 2; continue }
                if let found = Self.kinds.filter({ words[place...].starts(with: $0.0) }).max(by: { $0.0.count < $1.0.count }) {
                    guard kind == nil || kind == found.1 else { return nil }
                    (kind, place) = (found.1, place + found.0.count)
                    // "Stack 20", "bracket of 5", "bulb for 2 minutes"
                    let start = place
                    _ = skip(["of", "with", "for"])
                    if let time = time() {
                        // Only one exposure has a length of its own.
                        guard found.1 == .bulb else { return nil }
                        length = time
                    } else if self.stops() != nil { place = start } else if let number = number(), number == number.rounded(), number >= 1, number <= 1000 {
                        bare = Int(number)
                        _ = skip(["x", "times"])
                    } else { place = start }
                    continue
                }
                if skip(Self.repeats) { isRepeated = true; continue }
                if skip([["self", "timer"], ["self-timer"], ["timer"], ["countdown"], ["delay"], ["delayed"]]) {
                    if delay == nil {
                        _ = skip(["of", "for", "in", "with"])
                        delay = time() ?? number()
                        // "Self timer" alone is what a camera does: ten seconds.
                        if delay == nil { delay = 10 }
                    }
                    continue
                }
                if skip(["every"]) {
                    if let time = time() ?? number() { every = time } else { return nil }
                    continue
                }
                if skip([["plus", "minus"], ["plus", "or", "minus"], ["+/-"], ["±"]]) {
                    guard let amount = self.stops() ?? number() else { return nil }
                    (stops, isAround) = (amount, true)
                    continue
                }
                let start = place
                if words[place] == "for" || words[place] == "over" {
                    place += 1
                    _ = skip(["the", "next"])
                    if let time = time() { length = time; continue }
                    place = start
                }
                if ["in", "after"].contains(words[place]) {
                    place += 1
                    if let time = time() { delay = time; continue }
                    place = start
                }
                if let amount = self.stops() {
                    stops = amount
                    _ = skip([["apart"], ["each"], ["between", "them"], ["between"], ["difference"], ["steps"]])
                    continue
                }
                if let time = time() {
                    if skip([["exposure"], ["exposures"], ["long", "exposure"], ["bulb"], ["bulb", "exposure"]]) { (kind, length) = (.bulb, time); continue }
                    if skip([["self", "timer"], ["self-timer"], ["timer"], ["delay"], ["countdown"]]) { delay = time; continue }
                    if skip([["apart"], ["between", "photos"], ["between", "shots"], ["between"], ["interval"], ["intervals"]]) { every = time; continue }
                    if isRepeated { length = time; continue }
                    return nil
                }
                if let size = Self.sizes[words[place]], skipSize() {
                    step = size
                    _ = skip([["between", "photos"], ["between", "shots"], ["apart"], ["between"]])
                    continue
                }
                if let number = number() {
                    guard number == number.rounded(), number >= 1, number <= 9999 else { return nil }
                    let whole = Int(number)
                    if skip(Self.photos) { count = whole; continue }
                    if skip(["times", "rounds", "x"]) { times = whole; continue }
                    if skip([["steps", "between", "photos"], ["steps", "between", "shots"], ["steps", "between"], ["steps", "apart"], ["step", "between"], ["step", "apart"]]) { spacing = whole; continue }
                    // "20 focus stack" and "stack, 20"
                    bare = whole
                    continue
                }
                if ["by", "with", "using", "the", "in", "changing"].contains(words[place]), let named = named() { setting = named; continue }
                if skip(["photo", "picture", "shot", "photos", "pictures", "shots", "frame", "frames"]) { isOnePhoto = true; continue }
                if skip(Self.fillers) { continue }
                return nil
            }

            if let bare {
                guard count == nil, kind == .stack || kind == .bracket || isRepeated || every != nil else { return nil }
                count = bare
            }
            guard kind != nil || isRepeated || every != nil || delay != nil && (isOnePhoto || count != nil || words.contains { $0.hasSuffix("timer") || $0 == "countdown" }) else { return nil }
            plan.shot = kind ?? .single
            if direction != nil || step != nil || spacing != nil { guard kind == .stack else { return nil } }
            if stops != nil || setting != nil { guard kind == .bracket else { return nil } }
            plan.delay = min(delay ?? 0, 86_400)
            plan.interval = max(every ?? plan.interval, 0.5)
            switch plan.shot {
            case .single: break
            case .stack:
                if let count { guard (2...300).contains(count) else { return nil } }
                plan.stackCount = count ?? plan.stackCount
                plan.stackDirection = direction ?? .far
                plan.stackStep = step ?? plan.stackStep
                if let spacing { guard (1...20).contains(spacing) else { return nil } }
                plan.stackSpacing = spacing ?? 1
            case .bracket:
                if let count { guard (2...19).contains(count) else { return nil } }
                // Always odd, so that the middle one has the exposure on the dials.
                plan.bracketCount = max((count ?? 3) | 1, 3)
                plan.bracketSetting = setting ?? plan.bracketSetting
                // "Plus minus 2" is how far the outer two go, and not from one to the next.
                plan.bracketStops = (stops ?? 1) / (isAround ? Double(plan.bracketCount / 2) : 1)
                guard plan.bracketStops > 0.2, plan.bracketStops <= 5 else { return nil }
            case .bulb:
                if every == nil, !isRepeated {
                    plan.bulbSeconds = length ?? plan.bulbSeconds
                    length = nil
                }
                guard plan.bulbSeconds >= 1, plan.bulbSeconds <= 86_400 else { return nil }
                if let count { times = count }
            }
            let isAgain = isRepeated || every != nil || isEndless
            if let times { plan.rounds = times } else if plan.shot == .single, let count { plan.rounds = count } else if let length {
                guard isAgain else { return nil }
                // One at the start, and one more after each interval.
                plan.rounds = max(Int((length / plan.interval).rounded(.down)) + 1, 1)
            } else if isAgain { plan.rounds = 0 }
            if isEndless { plan.rounds = 0 }
            return plan
        }

        private mutating func skipSize() -> Bool {
            guard place + 1 < words.count, ["step", "steps"].contains(words[place + 1]) else { return false }
            place += 2
            return true
        }

        /// "by aperture", "with the ISO"
        private mutating func named() -> CameraSetting? {
            let start = place
            _ = skip(["by", "with", "using", "in", "changing"])
            _ = skip(["the"])
            if place < words.count, let setting = Self.settings[words[place]] {
                place += 1
                _ = skip(["speed"])
                return setting
            }
            place = start
            return nil
        }
    }

    // MARK: What it will do

    /// "Focus stack, 20 photos, near to far, small steps"
    public static func words(for plan: SeriesPlan) -> String {
        func number(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String((value * 10).rounded() / 10) }
        func time(_ seconds: Double) -> String {
            if seconds >= 3600, seconds.truncatingRemainder(dividingBy: 3600) == 0 { return seconds == 3600 ? "1 hour" : "\(number(seconds / 3600)) hours" }
            if seconds >= 60, seconds.truncatingRemainder(dividingBy: 30) == 0 { return seconds == 60 ? "1 minute" : "\(number(seconds / 60)) minutes" }
            return seconds == 1 ? "1 second" : "\(number(seconds)) seconds"
        }
        var parts: [String]
        switch plan.shot {
        case .single: parts = [plan.rounds == 0 ? "Photos" : plan.rounds == 1 ? "1 photo" : "\(plan.rounds) photos"]
        case .stack:
            parts = ["Focus stack", "\(plan.stackCount) photos", plan.stackDirection == .far ? "near to far" : "far to near", "\(plan.stackStep.rawValue.lowercased()) steps"]
            if plan.stackSpacing > 1 { parts.append("\(plan.stackSpacing) steps apart") }
        case .bracket:
            parts = ["Bracket", "\(plan.bracketCount) photos", "\(SetCheck.stops(plan.bracketStops)) apart"]
            if let setting = plan.bracketSetting { parts.append("by \([CameraSetting.aperture: "aperture", .iso: "ISO"][setting] ?? "shutter speed")") }
        case .bulb: parts = ["Bulb", time(plan.bulbSeconds)]
        }
        if plan.rounds != 1 {
            let every = "every \(time(plan.interval))"
            if plan.shot == .single { parts[0] += " \(every)" } else { parts.append(every) }
            if plan.rounds == 0 { parts.append("until stopped") } else if plan.shot != .single { parts.append("\(plan.rounds) times") }
        }
        if plan.delay > 0 { parts.append("starts in \(time(plan.delay))") }
        return parts.joined(separator: ", ")
    }
}
