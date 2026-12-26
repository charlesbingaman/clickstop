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
        public var isWhole: Bool { !wishes.isEmpty && unclear.isEmpty }
    }

    public static func read(_ text: String) -> Sentence {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 300 else { return Sentence() }
        if let whole = one(text) { return Sentence(wishes: whole) }
        let clauses = clauses(text)
        if clauses.count > 1, clauses.count <= 10, let all = join(clauses) { return Sentence(wishes: tidy(all)) }
        // Some of it is clear, and the rest is named.
        let order = SpokenCommand.order(text)
        return order.isWorthDoing ? Sentence(wishes: [.orders(cased(order.commands, text))], unclear: order.unclear) : Sentence()
    }

    /// The fewest pieces that are each understood as a whole. Commas and "and" can also stand inside of one.
    private static func join(_ clauses: [String]) -> [Wish]? {
        var best: [[Wish]?] = Array(repeating: nil, count: clauses.count) + [[]]
        for start in clauses.indices.reversed() {
            for end in (start + 1)...clauses.count {
                guard let rest = best[end] else { continue }
                if let known = best[start], known.count <= rest.count + 1 { continue }
                // All of them together were tried first.
                guard end - start < clauses.count, let first = one(clauses[start..<end].joined(separator: ", ")) else { continue }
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
    private static func one(_ text: String) -> [Wish]? {
        if let wishes = newShoot(text) { return wishes }
        // Before the rest: "a photo in 10 seconds" is a self-timer, and no exposure of ten seconds.
        if let plan = SeriesWords.read(text), !plan.isJustOnePhoto { return [.series(plan)] }
        if let find = find(text) { return [.find(find)] }
        if let orders = SpokenCommand.read(text, isAddressed: true) { return [.orders(cased(orders, text))] }
        return turn(text).map { [$0] }
    }

    /// At commas, "and", "then", and where a series begins without any of them.
    static func clauses(_ text: String) -> [String] {
        var text = text.replacingOccurrences(of: #"[,;]\s+|\s+(and then|and|then)\s+|\.\s+"#, with: "\u{1}", options: [.regularExpression, .caseInsensitive])
        // "f2.8,ISO 400"
        text = text.replacingOccurrences(of: #",(?=[a-zA-Z])"#, with: "\u{1}", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?<=[^\u0001\s])\s+(?=((take|shoot|start|do|make|run) )?(an? )?(focus stack|bracket|hdr|time-?\s?lapse))"#, with: "\u{1}", options: [.regularExpression, .caseInsensitive])
        return text.split(separator: "\u{1}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: Names

    /// "new shoot Smith wedding", "start a new shoot called Smith, f8, ISO 100"
    private static func newShoot(_ text: String) -> [Wish]? {
        guard let start = text.range(of: #"^((start|create|make|begin|open) )?(an? )?new (shoot|session|project|job)( (called|named|for|with the name))?:? +"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let name = text[start.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " \"\u{201C}\u{201D}."))
        guard !name.isEmpty, name.count <= 120, !["called", "named", "for"].contains(name.lowercased()) else { return nil }
        // What comes after a comma is part of the name, unless it is something to do.
        if let comma = name.firstIndex(of: ",") {
            let rest = read(String(name[name.index(after: comma)...]))
            if rest.isWhole { return [.newShoot(String(name[..<comma]))] + rest.wishes }
        }
        return [.newShoot(name)]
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
