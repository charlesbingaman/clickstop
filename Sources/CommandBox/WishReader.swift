import Assist
import Cameras
import Foundation
import Shortcuts

/// Understands what was typed as one or several things to do: "f8, ISO 100, hide the grid and stack 20 photos front to back".
/// It works by fixed rules on this Mac, so the same words always do the same.
public struct WishReader {
    public struct Sentence: Equatable, Sendable {
        /// In their order.
        public var wishes: [Wish] = []
        /// What means nothing here.
        public var unclear: [String] = []
        /// Whether a photo or a series was asked for and is not taken, because what is left out could change it.
        public var holdsBack = false
        public var isWhole: Bool { !wishes.isEmpty && unclear.isEmpty && !holdsBack }

        /// Leaves out what takes photos.
        /// - Parameter keepsPlan: whether a series is still set up, to be looked at and started by hand.
        mutating func holdBack(keepsPlan: Bool) {
            guard wishes.contains(where: { if case .setUp = $0 { !keepsPlan } else { $0.takesPhotos } }) else { return }
            holdsBack = true
            wishes = wishes.compactMap { wish in
                switch wish {
                case .series(let plan), .setUp(let plan): return keepsPlan ? .setUp(plan) : nil
                case .orders(let orders):
                    let rest = orders.filter { $0 != .shoot && $0 != .record(true) }
                    return rest.isEmpty ? nil : .orders(rest)
                default: return wish.takesPhotos ? nil : wish
                }
            }
        }
    }

    /// "Don't take a photo": it must start nothing.
    static func isRefused(_ text: String) -> Bool {
        text.range(of: #"^(please )?(cancel|stop)\b|\b(don'?t|do not|never|not)\b"#, options: [.regularExpression, .caseInsensitive]) != nil && text.range(of: #"\buntil\b"#, options: [.regularExpression, .caseInsensitive]) == nil
    }

    /// - Parameter lexicon: what has a name now.
    public static func read(_ text: String, _ lexicon: Lexicon = .commands) -> Sentence {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 300 else { return Sentence() }
        if let halt = halted(text, lexicon) { return Sentence(wishes: halt) }
        var sentence = understood(rewritten(text, lexicon.hasPhoto), lexicon)
        // "Don't take a photo" is no order to take one.
        if isRefused(text) { sentence.holdBack(keepsPlan: false) }
        return sentence.wishes.isEmpty ? Sentence() : sentence
    }

    /// "Cancel the timelapse" must never start one.
    private static func halted(_ text: String, _ lexicon: Lexicon) -> [Wish]? {
        guard text.range(of: #"^(please )?(stop|cancel|end|abort|quit|finish|halt|kill) (the |this |that |my |taking |shooting |running )*(series|time-?\s?lapse|interval|intervals|stack|stacking|focus stack|focus stacking|bracket|bracketing|bracket series|hdr|bulb|exposure|long exposure|burst|photos|pictures|shooting|self-?\s?timer|timer|countdown)$"#, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        return text.lowercased().contains("burst") ? lexicon.wish("burst off", isExact: true).map { [$0] } ?? [] : [.orders([.halt])]
    }

    private static func understood(_ text: String, _ lexicon: Lexicon) -> Sentence {
        if let new = newShoot(text, lexicon) { return new }
        if let whole = one(text, lexicon, isAlone: true) { return Sentence(wishes: whole) }
        let clauses = led(clauses(text), lexicon)
        if clauses.count > 1, clauses.count <= 10 {
            if let all = join(clauses, lexicon) { return Sentence(wishes: tidy(all)) }
            if let some = some(of: clauses, lexicon) { return some }
        }
        let order = SpokenCommand.order(text)
        guard order.isWorthDoing else { return begun(text) ?? Sentence() }
        let orders = Wish.orders(cased(order.commands, text))
        // "Manual mode f8 daylight raw": what no dial knows can still have a name.
        let named = order.unclear.map { part in lexicon.wish(part, isExact: false).map { [$0] } ?? all(part.split(separator: " ").map { lexicon.wish(String($0), isExact: false) }) }
        if !named.isEmpty, let named = all(named) { return Sentence(wishes: [orders] + named.flatMap { $0 }) }
        var sentence = Sentence(wishes: [orders], unclear: order.unclear)
        // "Take a photo with flash" would be another photo without it.
        if !order.unclear.isEmpty { sentence.holdBack(keepsPlan: true) }
        return sentence
    }

    // MARK: Some of it

    /// What is clear is done, and the rest is named.
    private static func some(of clauses: [String], _ lexicon: Lexicon) -> Sentence? {
        var sentence = Sentence(), isRisky = false, isRefused = false
        var clear = 0
        for clause in clauses {
            if let halt = halted(clause, lexicon) {
                (clear, isRefused) = (clear + 1, true)
                sentence.wishes += halt
            } else if let wishes = one(clause, lexicon) {
                clear += 1
                sentence.wishes += wishes
            } else if self.isRefused(clause), clause.range(of: #"\b(photo|photos|picture|pictures|shot|shoot|series|stack|bracket|time-?\s?lapse|record|video|movie)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
                // It is heeded, and so it is not left out.
                (clear, isRefused) = (clear + 1, true)
            } else if let part = begun(clause) {
                clear += 1
                sentence.wishes += part.wishes
                sentence.unclear += part.unclear
                sentence.holdsBack = true
            } else {
                sentence.unclear.append(clause)
                // "Take 3 photos and send them to the client": the photos are the same without it.
                if !sentence.wishes.contains(where: \.takesPhotos) || !isAfterward(clause) { isRisky = true }
            }
        }
        sentence.wishes = tidy(sentence.wishes)
        // Words for the search can look like marks: "red, dress, sunset".
        let isWork = sentence.wishes.contains { if case .orders(let orders) = $0 { orders.contains { if case .act = $0 { false } else { true } } } else { true } }
        guard !sentence.wishes.isEmpty, isWork || (clauses.count - clear) * 2 <= clauses.count, !sentence.wishes.contains(where: { if case .find = $0 { true } else { false } }) else { return nil }
        if isRefused { sentence.holdBack(keepsPlan: false) } else if isRisky { sentence.holdBack(keepsPlan: true) }
        return sentence
    }

    /// What happens to photos that are there already.
    private static func isAfterward(_ clause: String) -> Bool {
        clause.range(of: #"^(please )?(send|upload|e-?mail|mail|post|share|print|save|export|publish|text|tweet|copy|back up|show|open|edit|import|move|deliver|rename)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "Focus stack, 20 photos with extra sparkle": how a series begins that goes on with something unknown. It is only set up.
    private static func begun(_ text: String) -> Sentence? {
        guard !isRefused(text) else { return nil }
        var words = text.split(separator: " ").map(String.init), rest: [String] = []
        while words.count > 1 {
            rest.insert(words.removeLast(), at: 0)
            guard let plan = SeriesWords.read(words.joined(separator: " ")), !plan.isJustOnePhoto else { continue }
            // "With" belongs to what comes after it.
            while let last = words.last, ["with", "in", "and", "the", "a", "an", "of", "by", "for", "to", "at", "from", "using"].contains(last.lowercased()) { rest.insert(last, at: 0); words.removeLast() }
            return Sentence(wishes: [.setUp(plan)], unclear: [rest.joined(separator: " ")], holdsBack: true)
        }
        return nil
    }

    private static func all<Item>(_ some: [Item?]) -> [Item]? { some.contains { $0 == nil } ? nil : some.compactMap { $0 } }

    /// "Turn on peaking and histogram" turns on both, and "grid and histogram off" turns off both.
    private static func led(_ clauses: [String], _ lexicon: Lexicon) -> [String] {
        var clauses = clauses, lead: Bool?
        func own(_ text: String) -> Bool? { Lexicon.turned(WordMatch.words(text)).flatMap { lexicon.isSwitch($0.rest.joined(separator: " ")) ? $0.isOn : nil } }
        for place in clauses.indices {
            if let isOn = own(clauses[place]) { lead = isOn } else if let isOn = lead, lexicon.isSwitch(clauses[place]) { clauses[place] = "turn \(isOn ? "on" : "off") \(clauses[place])" } else { lead = nil }
        }
        lead = nil
        for place in clauses.indices.reversed() {
            let words = WordMatch.words(clauses[place])
            if let last = words.last, last == "on" || last == "off", own(clauses[place]) != nil, words.first != "turn" { lead = last == "on" } else if let isOn = lead, lexicon.isSwitch(clauses[place]) { clauses[place] = "turn \(isOn ? "on" : "off") \(clauses[place])" } else { lead = nil }
        }
        return clauses
    }

    /// The fewest pieces that are each understood as a whole. Commas and "and" can also stand inside of one.
    private static func join(_ clauses: [String], _ lexicon: Lexicon) -> [Wish]? {
        var best: [[Wish]?] = Array(repeating: nil, count: clauses.count) + [[]]
        for start in clauses.indices.reversed() {
            for end in (start + 1)...clauses.count {
                guard let rest = best[end] else { continue }
                if let known = best[start], known.count <= rest.count + 1 { continue }
                // All of them together were tried first.
                guard end - start < clauses.count, let first = one(clauses[start..<end].joined(separator: ", "), lexicon) else { continue }
                best[start] = first + rest
            }
        }
        return best[0]
    }

    /// One plan and one state for each thing: "f4 ... f8" is sorted out by whoever reads the values.
    private static func tidy(_ wishes: [Wish]) -> [Wish] {
        wishes.reduce(into: []) { all, wish in
            if case .orders(let new) = wish, case .orders(let old)? = all.last { all[all.count - 1] = .orders(old + new) } else { all.append(wish) }
        }
    }

    /// Nil unless every word is clear.
    /// - Parameter isAlone: whether nothing else was typed. A bare name is then found in the list, with what is like it.
    private static func one(_ text: String, _ lexicon: Lexicon, isAlone: Bool = false) -> [Wish]? {
        if let new = newShoot(text, lexicon) { return new.isWhole ? new.wishes : nil }
        if let edit = PhotoWords.read(text, isOnShow: lexicon.hasPhoto) { return [.edit(edit)] }
        // One after the other, so that none of it goes to the camera with the rest.
        let parts = clauses(text)
        if parts.count > 1, parts.contains(where: { PhotoWords.read($0, isOnShow: lexicon.hasPhoto) != nil }) { return nil }
        if let name = capture(#"^(?:save|remember|store) (?:this |the |my |current |these )*(?:setup|settings|preset|setting)s? (?:as|called|named|under) (.+)$"#, text) { return [.saveSetup(name)] }
        if let wish = lexicon.wish(text, isExact: true) { return [wish] }
        // Before the rest: "a photo in 10 seconds" is a self-timer, and no exposure of ten seconds.
        if let plan = SeriesWords.read(text), !plan.isJustOnePhoto { return [.series(plan)] }
        if let find = find(text) { return [.find(find)] }
        if let orders = SpokenCommand.read(text, isAddressed: true) { return [.orders(cased(orders, text))] }
        if let wish = turn(text) ?? (isAlone ? nil : lexicon.wish(text, isExact: false)) { return [wish] }
        // One that is there already was found by its name.
        if let name = capture(#"^(?:go to|go back to|switch to|change to|start|open|use|back to) (?:the )?set (?:called |named )?(.+)$"#, text) { return [.orders([.nextSet(name)])] }
        return nil
    }

    private static func capture(_ pattern: String, _ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive), let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(match.range(at: 1), in: text) else { return nil }
        let name = text[range].trimmingCharacters(in: CharacterSet(charactersIn: " \"\u{201C}\u{201D}."))
        return name.isEmpty || name.count > 120 ? nil : name
    }

    /// Nobody says these, but people type them.
    private static func rewritten(_ text: String, _ hasPhoto: Bool) -> String {
        var text = text
        for (pattern, new) in [(#"\bover-?\s?exposed by (.+? stops?)\b"#, "$1 darker"), (#"\bunder-?\s?exposed by (.+? stops?)\b"#, "$1 brighter"), (#"^([+\-−]\s?\d(?:[.,]\d+)?(?:/\d)?)(?: ?(?:ev|stops?))?$"#, hasPhoto ? "exposure $1" : "compensation $1"),
                               (#"\b(\d+(?:\.\d+)?) ?sec\b"#, "$1 seconds"),
                               (#"^(minus|plus) (\d(?:[.,]\d+)?(?:/\d)?)$"#, hasPhoto ? "exposure $1 $2" : "compensation $1 $2"), (#"(\+/-|±)"#, "plus minus "), (#"^(?:burst of )?(\d{1,2}) (?:shots|photos|frames|pictures|images)$"#, "take $1 photos"), (#"^burst of (\d{1,2})$"#, "take $1 photos"),
                               (#"^wait (?:for )?(.+?),? (?:and |then |and then )?(?:take|shoot) (?:a |the )?(?:photo|picture|shot)$"#, "take a photo in $1"), (#"^(take|shoot) (a |the )?(photo|picture|shot) with (auto-?)?focus(ing)?$"#, "focus and take a photo")] {
            text = text.replacingOccurrences(of: pattern, with: new, options: [.regularExpression, .caseInsensitive])
        }
        // "5600" is a color temperature, but "6400" is an ISO.
        if let number = Int(text), (2500...10_000).contains(number), ![3200, 4000, 5000, 6400, 8000, 10_000].contains(number) { return "\(number) kelvin" }
        return text
    }

    /// At commas, "and", "then", and where a series begins without any of them.
    static func clauses(_ text: String) -> [String] {
        var text = text.replacingOccurrences(of: #"[,;]\s+|\s+(and then|but then|and|then|but)\s+|\.\s+"#, with: "\u{1}", options: [.regularExpression, .caseInsensitive])
        // "f2.8,ISO 400"
        text = text.replacingOccurrences(of: #",(?=[a-zA-Z])"#, with: "\u{1}", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?<=[^\u0001\s])\s+(?=((take|shoot|start|do|make|run) )?(an? )?(focus stack|bracket|hdr|time-?\s?lapse))"#, with: "\u{1}", options: [.regularExpression, .caseInsensitive])
        return text.split(separator: "\u{1}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: Names

    /// "new shoot Smith wedding", "start a new shoot called Smith, f8, ISO 100"
    private static func newShoot(_ text: String, _ lexicon: Lexicon) -> Sentence? {
        guard let start = text.range(of: #"^((start|create|make|begin|open) )?(an? )?new (shoot|session|project|job)( (called|named|for|with the name))?:? +"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let name = text[start.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " \"\u{201C}\u{201D}."))
        guard !name.isEmpty, name.count <= 120, !["called", "named", "for"].contains(name.lowercased()) else { return nil }
        // What comes after a comma is part of the name, unless it is something to do.
        if let comma = name.firstIndex(of: ",") {
            let rest = read(String(name[name.index(after: comma)...]), lexicon)
            // With only some of it clear, there has to be something for the camera in it. "Smith, red and blue wedding" is all a name.
            let isWork = rest.wishes.contains { if case .orders(let orders) = $0 { orders.contains(where: \.isSetting) } else { false } }
            if rest.isWhole || isWork { return Sentence(wishes: [.newShoot(String(name[..<comma]))] + rest.wishes, unclear: rest.unclear, holdsBack: rest.holdsBack) }
        }
        return Sentence(wishes: [.newShoot(name)])
    }

    /// The reader for spoken words has no capitals, but whoever types them means them.
    private static func cased(_ orders: [SpokenCommand], _ text: String) -> [SpokenCommand] {
        orders.map { order in
            guard case .nextSet(let name?) = order, let place = text.range(of: name, options: .caseInsensitive) else { return order }
            let typed = String(text[place])
            return typed == typed.lowercased() ? order : .nextSet(typed)
        }
    }

    // MARK: Finding photos

    /// "show my picks", "photos with 4 stars or more", "find red dress"
    static func find(_ text: String) -> String? {
        if let known = FindWords.read(text) { return known }
        var words = WordMatch.words(text)
        let verbs: [[String]] = [["search", "for"], ["search"], ["find"], ["look", "for"], ["filter", "by"], ["filter"], ["show", "me"], ["show"], ["list"]]
        guard let verb = verbs.first(where: { words.starts(with: $0) }) else {
            let known = marks(words)
            // "Picks" and "4 stars or more" are photos, while "pick" and "4 stars" are what is done to one.
            return words.contains("photos") || words == ["picks"] || words == ["rejects"] || words.contains("more") || words.contains("least") ? known : nil
        }
        words = Array(words.dropFirst(verb.count).drop { ["me", "my", "all", "the", "only"].contains($0) })
        guard !words.isEmpty else { return nil }
        if let known = marks(words) { return known }
        let isSearch = ["search", "find", "look", "filter"].contains(verb[0]), isAboutPhotos = ["photos", "pictures", "images", "shots"].contains(words[0])
        guard isSearch || isAboutPhotos else { return nil }
        // "Find dust" and "find flaws" look at one photo, "find photos" opens the search.
        if words.count == 1, isAboutPhotos || ["dust", "flaws", "hair", "it"].contains(words[0]) || SpokenCommand.read(text, isAddressed: true) != nil { return nil }
        // As it was typed, because the search knows signs such as "iso>800".
        let typed = text.split(whereSeparator: \.isWhitespace).map(String.init).drop { word in
            let word = word.lowercased()
            return verb.contains(word) || ["me", "my", "all", "the", "only", "photos", "pictures", "images", "shots", "of", "with", "from", "showing", "where"].contains(word)
        }
        return typed.isEmpty ? nil : typed.joined(separator: " ")
    }

    private static func marks(_ all: [String]) -> String? {
        let words = all.filter { !["photos", "pictures", "images", "shots", "photo", "with", "the", "my", "all", "that", "are", "have", "i", "of", "at", "a", "label", "labels", "labeled", "marked"].contains($0) }
        let isUp = words.contains { ["more", "least", "up", "over", "above"].contains($0) }
        let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "1": 1, "2": 2, "3": 3, "4": 4, "5": 5, "1+": 1, "2+": 2, "3+": 3, "4+": 4]
        if let count = words.lazy.compactMap({ numbers[$0] }).first, words.contains(where: { $0.hasPrefix("star") }),
           words.allSatisfy({ numbers[$0] != nil || $0.hasPrefix("star") || ["or", "and", "more", "least", "up", "better"].contains($0) }) {
            return isUp || words.contains { $0.hasSuffix("+") } ? "stars>=\(count)" : "stars:\(count)"
        }
        guard words.count == 1 else { return nil }
        switch words[0] {
        case "picks", "picked", "keepers", "selects", "flagged": return "is:pick"
        case "rejects", "rejected": return "is:reject"
        case "unrated", "unmarked", "unjudged": return "is:unrated"
        case "unflagged": return "is:unflagged"
        case "red", "yellow", "green", "blue", "purple": return all.contains { $0.hasPrefix("label") || $0 == "marked" } ? "color:\(words[0])" : nil
        default: return nil
        }
    }

    // MARK: On and off

    private static let switches: [(command: KeyCommand, match: WordMatch)] = KeyCommand.allCases.compactMap { command in
        CommandName.of(command).flatMap { $0.isSwitch ? (command, WordMatch($0.title, $0.words)) : nil }
    }

    /// "turn on focus peaking", "hide the grid", "histogram off"
    static func turn(_ text: String) -> Wish? {
        var words = WordMatch.words(text).filter { $0 != "please" }
        guard words.count > 1 else { return nil }
        let leads: [([String], Bool)] = [(["turn", "on"], true), (["switch", "on"], true), (["enable"], true), (["activate"], true), (["show"], true), (["show", "me"], true), (["turn", "off"], false), (["switch", "off"], false),
                                         (["disable"], false), (["deactivate"], false), (["hide"], false), (["no"], false), (["remove"], false), (["stop", "showing"], false), (["close"], false)]
        let isOn: Bool
        if let lead = leads.filter({ words.starts(with: $0.0) }).max(by: { $0.0.count < $1.0.count }) {
            isOn = lead.1
            words.removeFirst(lead.0.count)
        } else if let last = words.last, last == "on" || last == "off" {
            isOn = last == "on"
            words.removeLast()
            if ["turn", "switch", "put"].contains(words.first ?? "") { words.removeFirst() }
        } else { return nil }
        words.removeAll { ["the", "my", "me"].contains($0) }
        guard !words.isEmpty else { return nil }
        let found = switches.compactMap { command, match in match.worth(words, isOpen: false).map { (command: command, worth: $0) } }.sorted { $0.worth > $1.worth }
        // Between two that fit equally well, the list below has both.
        guard let first = found.first, first.worth > 0.58, found.count == 1 || first.worth - found[1].worth > 0.02 else { return nil }
        return .turn(first.command, isOn)
    }
}
