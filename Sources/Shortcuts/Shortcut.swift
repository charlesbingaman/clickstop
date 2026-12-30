import Foundation
import Words

/// One press: a key and what is held with it. Written as Apple writes it: "⇧⌘I", "Space", "⌥1".
public struct KeyStroke: Hashable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1), option = Modifiers(rawValue: 2), shift = Modifiers(rawValue: 4), command = Modifiers(rawValue: 8)
    }

    /// What is printed on the key: "A", "7", ",", or a name such as "Space" or "Left".
    public let key: String
    public let modifiers: Modifiers

    public init(_ key: String, _ modifiers: Modifiers = []) { (self.key, self.modifiers) = (key, modifiers) }

    /// The keys that have a name, and how they are shown and read out where that is something else.
    static let named: [String: (sign: String, words: String)] = [
        "Space": ("Space", "Space"), "Return": ("Return", "Return"), "Tab": ("Tab", "Tab"), "Esc": ("Esc", "Escape"), "Delete": ("Delete", "Delete"),
        "Left": ("←", "Left Arrow"), "Right": ("→", "Right Arrow"), "Up": ("↑", "Up Arrow"), "Down": ("↓", "Down Arrow"),
        "Home": ("Home", "Home"), "End": ("End", "End"), "PageUp": ("Page Up", "Page Up"), "PageDown": ("Page Down", "Page Down"),
    ]

    /// In the order of Apple's menus.
    private static let signs: [(Modifiers, sign: Character, words: String)] = [
        (.control, "⌃", "Control"), (.option, "⌥", "Option"), (.shift, "⇧", "Shift"), (.command, "⌘", "Command"),
    ]

    /// Nil if it is not the name of a key.
    public init?(code: String) {
        var rest = Substring(code), modifiers = Modifiers()
        while rest.count > 1, let first = rest.first, let sign = Self.signs.first(where: { $0.sign == first }) {
            modifiers.insert(sign.0)
            rest = rest.dropFirst()
        }
        let key = String(rest)
        let isFunction = key.first == "F" && Int(key.dropFirst()).map((1...19).contains) == true
        guard key.count == 1 || isFunction || Self.named[key] != nil, key != " " else { return nil }
        self.init(key.count == 1 ? key.uppercased() : key, modifiers)
    }

    private var signs: String { String(Self.signs.filter { modifiers.contains($0.0) }.map(\.sign)) }

    /// How it is kept in a file.
    public var code: String { signs + key }
    /// How it is shown: "⇧⌘I", "⌘↓".
    public var title: String { signs + (Self.named[key].map { loc(key: $0.sign) } ?? key) }
    /// How it is read out: "Shift Command I".
    public var words: String { (Self.signs.filter { modifiers.contains($0.0) }.map { loc(key: $0.words) } + [Self.named[key].map { loc(key: $0.words) } ?? key]).joined(separator: " ") }

    public var withoutShift: KeyStroke { KeyStroke(key, modifiers.subtracting(.shift)) }
    /// A menu may listen for it, because it types nothing.
    public var suitsMenus: Bool { !modifiers.isDisjoint(with: [.command, .control]) }
}

/// One press, or two one after the other, as R and then L.
public struct Shortcut: Hashable, Sendable {
    public let strokes: [KeyStroke]

    public init(_ strokes: KeyStroke...) { self.strokes = strokes }

    public init?(code: String) {
        let strokes = code.split(separator: " ").map { KeyStroke(code: String($0)) }
        guard (1...2).contains(strokes.count), !strokes.contains(nil) else { return nil }
        self.strokes = strokes.compactMap { $0 }
    }

    public var code: String { strokes.map(\.code).joined(separator: " ") }
    /// "⇧⌘I", "R then L"
    public var title: String { inOrder(strokes.map(\.title)) }
    public var words: String { inOrder(strokes.map(\.words)) }
    private func inOrder(_ names: [String]) -> String { names.dropFirst().reduce(names.first ?? "") { loc("\($0) then \($1)") } }

    /// The only press. Nil if there are two.
    public var single: KeyStroke? { strokes.count == 1 ? strokes[0] : nil }

    /// Whether one could not tell which of the two is meant, or would never get to the longer one.
    func isInTheWay(of other: Shortcut) -> Bool { zip(strokes, other.strokes).allSatisfy { $0 == $1 } }
}

extension KeyStroke: ExpressibleByStringLiteral {
    /// For keys that are written in the code. Those that people choose go through `init(code:)`.
    public init(stringLiteral code: String) {
        guard let stroke = KeyStroke(code: code) else { preconditionFailure("\(code) is not a key") }
        self = stroke
    }
}

extension Shortcut: ExpressibleByStringLiteral {
    /// For shortcuts that are written in the code. Those that people choose go through `init(code:)`.
    public init(stringLiteral code: String) {
        guard let shortcut = Shortcut(code: code) else { preconditionFailure("\(code) is not a shortcut") }
        self = shortcut
    }
}
