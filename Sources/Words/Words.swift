import Foundation

/// A text for people, as it is written in the code: in English, with the values in it. The English text is also what a translation
/// is found by, with "%@" in place of each value.
public struct Phrase: ExpressibleByStringInterpolation, Sendable {
    let key: String
    let values: [String]

    public init(stringLiteral value: String) { (key, values) = (value, []) }

    public init(stringInterpolation: StringInterpolation) {
        values = stringInterpolation.values
        // Without values nothing is filled in, so a percent sign is only itself.
        key = values.isEmpty ? stringInterpolation.plain : stringInterpolation.key
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        var key = "", plain = ""
        var values: [String] = []

        public init(literalCapacity: Int, interpolationCount: Int) { values.reserveCapacity(interpolationCount) }

        public mutating func appendLiteral(_ literal: String) {
            key += literal.replacingOccurrences(of: "%", with: "%%")
            plain += literal
        }

        public mutating func appendInterpolation<Value>(_ value: Value) {
            key += "%@"
            values.append("\(value)")
        }
    }
}

/// Gives a text in the language of the app, which is the first of the Mac's languages that Clickstop has. English if there is no translation.
///
/// Text, Button and the other controls of SwiftUI do the same with a text that is written right into them without values. Everything
/// else that people see or hear goes through here. Names that someone has typed, files and saved settings never do.
///
/// - Parameter context: tells apart two meanings of one English text, such as "noun" and "verb".
public func loc(_ phrase: Phrase, _ context: String? = nil) -> String { WordTable.shared.text(phrase.key, phrase.values, context) }

public struct WordTable: Sendable {
    /// What the app speaks now. It does not change while the app runs.
    public static let shared = WordTable(of: nil)
    /// The manual and the tour, which are long and seldom open.
    static let help = WordTable(of: "Help")

    private init(of table: String?) {
        self.init(language: Bundle.main.preferredLocalizations.first ?? "en") { key in
            let found = Bundle.main.localizedString(forKey: key, value: "\u{0}", table: table)
            return found == "\u{0}" ? nil : found
        }
    }

    /// Such as "en" or "de".
    public let language: String
    private let find: @Sendable (String) -> String?

    public init(language: String, find: @escaping @Sendable (String) -> String?) {
        (self.language, self.find) = (language, find)
    }

    public var isEnglish: Bool { language.hasPrefix("en") }

    func text(_ key: String, _ values: [String], _ context: String?) -> String {
        var pattern = key
        if !isEnglish, let found = context.flatMap({ find("\(key)|\($0)") }) ?? find(key) { pattern = found }
        return values.isEmpty ? pattern : Self.fill(pattern, with: values)
    }

    /// Puts the values in: "%@" takes the next one, "%2$@" the second, and "%%" is a percent sign.
    static func fill(_ pattern: String, with values: [String]) -> String {
        var text = "", rest = Substring(pattern), next = 0
        while let sign = rest.firstIndex(of: "%") {
            text += rest[..<sign]
            rest = rest[rest.index(after: sign)...]
            if rest.first == "%" {
                text += "%"
                rest = rest.dropFirst()
            } else if rest.first == "@" {
                if values.indices.contains(next) { text += values[next] }
                next += 1
                rest = rest.dropFirst()
            } else if let end = rest.firstIndex(of: "@"), rest[..<end].last == "$", let place = Int(rest[..<end].dropLast()) {
                if values.indices.contains(place - 1) { text += values[place - 1] }
                rest = rest[rest.index(after: end)...]
            } else {
                text += "%"
            }
        }
        return text + rest
    }
}

/// The same for a text that is written elsewhere, such as the raw value of a choice, or put together, such as "%@ photos".
public func loc(key: String, _ values: String...) -> String { WordTable.shared.text(key, values, nil) }

/// The same for the manual and the tour, where each line is a text of its own.
public func loc(help text: String) -> String {
    let words = WordTable.help
    return words.isEnglish ? text : text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "" : words.text(String($0), [], nil) }.joined(separator: "\n")
}

/// "red and blue", for two or more names.
public func both(_ names: [String]) -> String {
    names.dropFirst().reduce(names.first ?? "") { loc("\($0) and \($1)") }
}

extension String {
    /// A title in the middle of a sentence: "Shutter Speed" becomes "shutter speed". German keeps the capital letters of its nouns.
    public var inSentence: String {
        let words = WordTable.shared
        return words.isEnglish ? lowercased() : words.language.hasPrefix("de") ? self : prefix(1).lowercased() + dropFirst()
    }

    /// The same for a sentence that keeps the capital letters inside it, as names have them.
    public var startInSentence: String { WordTable.shared.language.hasPrefix("de") ? self : prefix(1).lowercased() + dropFirst() }
}
