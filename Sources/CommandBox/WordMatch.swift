import Foundation

/// Finds names by some of their words, by the beginnings of words, and with a slip of the finger in them.
struct WordMatch: Sendable {
    let title: [String]
    let others: [String]

    init(_ title: String, _ others: String = "") { (self.title, self.others) = (Self.words(title), Self.words(others)) }

    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "wi-fi", with: "wifi")
            .split { !$0.isLetter && !$0.isNumber && !"/.+&:'%".contains($0) }.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".:'")) }.filter { !$0.isEmpty }
    }

    /// Words of a wish that say nothing about what is wished.
    static let small: Set<String> = ["a", "an", "the", "my", "me", "i", "to", "of", "please", "can", "you", "could", "want", "would", "like", "do", "is", "it", "this", "that", "let", "let's", "some", "how", "what", "where", "for", "with", "and", "in", "on", "go", "show", "open", "turn", "set", "change", "make", "use", "start", "give", "switch", "enable", "disable", "activate", "hide"]

    /// What is left to look for. If all of it is small, it is meant.
    static func wanted(_ text: String) -> [String] {
        let all = words(text), big = all.filter { !small.contains($0) }
        return big.isEmpty ? all : big
    }

    /// Japanese puts no space between words, so a word can stand anywhere.
    private static func isUnspaced(_ word: String) -> Bool { word.unicodeScalars.contains { (0x3040...0x9FFF).contains($0.value) } }

    /// How well it fits, from 0 to about 1. Nil if any word is missing.
    /// - Parameter isOpen: whether the last word may still grow.
    func worth(_ wanted: [String], isOpen: Bool = true) -> Double? {
        guard !wanted.isEmpty else { return nil }
        if wanted == title.filter({ !Self.small.contains($0) }) || wanted == title { return title.count == wanted.count ? 1.1 : 1.05 }
        var sum = 0.0, used: Set<Int> = []
        for (place, word) in wanted.enumerated() {
            let mayGrow = isOpen && place == wanted.count - 1 || word.count >= 3
            var best = 0.0, at: Int?
            for (index, own) in title.enumerated() {
                let worth = own == word ? 1 : mayGrow && own.hasPrefix(word) || Self.isUnspaced(word) && own.contains(word) ? 0.86 : Self.isSlip(word, own) ? 0.6 : 0
                if worth > best { (best, at) = (worth, index) }
            }
            for own in others where best < 0.75 {
                best = max(best, own == word ? 0.75 : mayGrow && own.hasPrefix(word) ? 0.62 : Self.isSlip(word, own) ? 0.42 : 0)
            }
            guard best > 0 else { return nil }
            if let at { used.insert(at) }
            sum += best
        }
        // "Focus" is more likely "Focus Mode" than "Take Photo Without Focusing".
        let share = Double(used.count) / Double(max(title.count, 1)), begins = title.first.map { own in wanted.contains { own.hasPrefix($0) } } ?? false
        return sum / Double(wanted.count) * 0.8 + share * 0.15 + (begins ? 0.05 : 0)
    }

    /// How well it fits if only some of the words are here. Nil if it is less than half of them, or none is really here.
    func share(_ wanted: [String]) -> Double? {
        let found = wanted.map { $0.count < 3 ? title.contains($0) ? 0.8 : 0 : worth([$0], isOpen: false) ?? 0 }, hits = found.count { $0 > 0 }
        guard hits > 0, hits * 2 >= wanted.count, zip(wanted, found).contains(where: { $0.count > 3 && $1 > 0.5 }) else { return nil }
        return found.reduce(0, +) / Double(wanted.count)
    }

    /// Whether one letter is wrong, missing, too many, or two have changed places. Also at the end of what is still being typed.
    static func isSlip(_ typed: String, _ word: String) -> Bool {
        guard typed.count >= 4, typed.first == word.first || typed.dropFirst().first == word.first else { return false }
        let typed = Array(typed), word = Array(word)
        if distance(typed, word) == 1 { return true }
        return typed.count >= 5 && word.count > typed.count && [typed.count - 1, typed.count, typed.count + 1].contains { $0 <= word.count && distance(typed, Array(word.prefix($0))) == 1 }
    }

    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        guard abs(a.count - b.count) <= 1 else { return 2 }
        if a.count == b.count {
            let wrong = a.indices.filter { a[$0] != b[$0] }
            if wrong.count == 2, wrong[1] == wrong[0] + 1, a[wrong[0]] == b[wrong[1]], a[wrong[1]] == b[wrong[0]] { return 1 }
            return min(wrong.count, 2)
        }
        let (short, long) = a.count < b.count ? (a, b) : (b, a), same = zip(short, long).prefix { $0 == $1 }.count
        return short.dropFirst(same).elementsEqual(long.dropFirst(same + 1)) ? 1 : 2
    }
}
