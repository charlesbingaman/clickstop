import Foundation
import Words

/// What someone types to find a shortcut: part of a name, or keys, as "⌘E", "cmd e", "shift+g", "r then l" or "space".
public struct KeySearch: Sendable {
    /// A press as far as it was typed. Without a key it is only what is held.
    private struct Press: Sendable {
        var modifiers: KeyStroke.Modifiers = []
        var key: String?

        func fits(_ stroke: KeyStroke) -> Bool { stroke.modifiers.isSuperset(of: modifiers) && (key == nil || key == stroke.key) }
    }

    private let words: [String]
    /// Empty if the text is not all keys.
    private let presses: [Press]
    /// One letter would be in nearly every name, and nobody calls a command "Command E".
    private let isOnlyKeys: Bool

    private static let held: [String: KeyStroke.Modifiers] = [
        "⌘": .command, "cmd": .command, "command": .command, "⌥": .option, "opt": .option, "option": .option, "alt": .option,
        "⌃": .control, "ctrl": .control, "control": .control, "⇧": .shift, "shift": .shift,
    ]
    private static let named: [String: String] = [
        "space": "Space", "spacebar": "Space", "return": "Return", "enter": "Return", "tab": "Tab", "esc": "Esc", "escape": "Esc", "delete": "Delete", "backspace": "Delete",
        "left": "Left", "right": "Right", "up": "Up", "down": "Down", "←": "Left", "→": "Right", "↑": "Up", "↓": "Down",
        "home": "Home", "end": "End", "pageup": "PageUp", "pagedown": "PageDown",
    ]

    /// Nil if nothing was typed.
    public init?(_ text: String) {
        let words = Self.plain(text).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }
        self.words = words
        let parts = words.flatMap(Self.split)
        var presses: [Press] = [], next = Press(), isAllKeys = true
        for part in parts {
            if let modifier = Self.held[part] {
                next.modifiers.insert(modifier)
            } else if let key = Self.named[part] ?? (part.count == 1 || Self.isFunction(part) ? part.uppercased() : nil) {
                next.key = key
                presses.append(next)
                next = Press()
            } else if !["then", "arrow", "key"].contains(part) || parts.count == 1 {
                isAllKeys = false
            }
        }
        if !next.modifiers.isEmpty { presses.append(next) }
        self.presses = isAllKeys ? presses : []
        isOnlyKeys = isAllKeys && !presses.isEmpty && parts.contains { $0.count == 1 || Self.held[$0] != nil }
    }

    public func finds(_ title: String, _ shortcuts: [Shortcut]) -> Bool {
        if !presses.isEmpty, shortcuts.contains(where: has) { return true }
        if isOnlyKeys { return false }
        let title = Self.plain(title), all = Set(title.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        return words.allSatisfy { $0.count == 1 ? all.contains($0) : title.contains($0) }
    }

    /// Whether one of them is what was typed, with nothing more to hold or press.
    public func isExact(_ shortcuts: [Shortcut]) -> Bool {
        shortcuts.contains { shortcut in
            shortcut.strokes.count == presses.count && zip(presses, shortcut.strokes).allSatisfy { $0.key == $1.key && $0.modifiers == $1.modifiers }
        }
    }

    private func has(_ shortcut: Shortcut) -> Bool {
        // One key may be either of two.
        if presses.count == 1 { return shortcut.strokes.contains(where: presses[0].fits) }
        return presses.count == shortcut.strokes.count && zip(presses, shortcut.strokes).allSatisfy { $0.fits($1) }
    }

    private static func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased() }
    private static func isFunction(_ word: String) -> Bool { word.first == "f" && Int(word.dropFirst()).map((1...19).contains) == true }

    /// "⇧⌘e" and "cmd+e" are more than one word. In "⌘+" the plus is the key.
    private static func split(_ word: String) -> [String] {
        var parts: [String] = [], rest = Substring(word)
        while let sign = rest.first, rest.count > 1, "⌘⌥⌃⇧".contains(sign) {
            parts.append(String(sign))
            rest = rest.dropFirst()
        }
        while let end = rest.dropFirst().firstIndex(where: { "+-".contains($0) }), held[String(rest[..<end])] != nil {
            parts.append(String(rest[..<end]))
            let after = rest[rest.index(after: end)...]
            // "cmd+" was typed as far as the plus, which may be the key.
            rest = after.isEmpty ? rest[end...] : after
        }
        return parts + [String(rest)]
    }
}

extension KeyPlace {
    /// What someone calls it.
    public var title: String {
        switch self {
        case .live: "Live View"
        case .photo: "Open Photo"
        case .grid: "Library"
        case .culling: "Culling"
        case .card: "Culling Before the Import"
        case .importing: "Import"
        }
    }

    /// What it is there for. The rest of the keys that work in it come after these.
    private var main: [KeySection] {
        switch self {
        case .live: [.shooting, .live, .camera]
        case .photo, .culling: [.photos, .marks]
        case .card: [.photos, .marks, .importing]
        case .grid: [.photos, .marks, .library]
        case .importing: [.importing]
        }
    }

    /// The most useful here first.
    public var sections: [KeySection] { main + KeySection.allCases.filter { !main.contains($0) } }

    fileprivate func isMain(_ section: KeySection) -> Bool { main.contains(section) }
}

/// How near keys are to what is on screen.
public enum KeyNearness: CaseIterable, Sendable { case here, everywhere, elsewhere }

extension KeyMap {
    public struct Chapter: Sendable {
        public let nearness: KeyNearness
        public var sections: [(section: KeySection, lines: [Line])]
    }

    /// Every command once: what works in this place, then what works everywhere, then the rest.
    /// - Parameters:
    ///   - search: Only what it finds, also commands without a key.
    ///   - title: As the command is called now, for example with the name of a setup.
    public func chapters(at place: KeyPlace, finding search: KeySearch? = nil, title: (KeyCommand) -> String = \.title) -> [Chapter] {
        KeyNearness.allCases.compactMap { nearness in
            let sections: [(section: KeySection, lines: [Line])] = place.sections.compactMap { section in
                let commands = KeyCommand.allCases.filter { command in
                    place.sections.first(where: command.sections.contains) == section && self.nearness(of: command, at: place) == nearness
                }
                let fixed = FixedKeys.all.filter { $0.section == section && $0.nearness(at: place) == nearness }
                let lines: [Line]
                if let search {
                    let found = commands.filter { search.finds(title($0), shortcuts(for: $0)) }
                    let exact = found.filter { search.isExact(shortcuts(for: $0)) }
                    lines = (exact + found.filter { !exact.contains($0) }).map { line(for: $0, title($0)) }
                        + fixed.filter { search.finds($0.title, $0.shortcuts) }.map(\.line)
                } else {
                    lines = self.lines(for: commands) + fixed.map(\.line)
                }
                return lines.isEmpty ? nil : (section, lines)
            }
            return sections.isEmpty ? nil : Chapter(nearness: nearness, sections: sections)
        }
    }

    private func nearness(of command: KeyCommand, at place: KeyPlace) -> KeyNearness {
        let all = bindings(of: command)
        let places = all.isEmpty ? command.places : all.reduce(into: Set()) { $0.formUnion($1.places) }
        return .of(places, command.sections, at: place)
    }
}

extension KeyNearness {
    fileprivate static func of(_ places: Set<KeyPlace>, _ sections: [KeySection], at place: KeyPlace) -> KeyNearness {
        guard places.contains(place) else { return .elsewhere }
        return places == KeyPlace.everywhere && !sections.contains(where: place.isMain) ? .everywhere : .here
    }
}

extension FixedKeys {
    fileprivate func nearness(at place: KeyPlace) -> KeyNearness {
        // Those that may be used for something else say nothing about where they are.
        let own: Set<KeyPlace> = switch section {
        case _ where !places.isEmpty: places
        case .app: KeyPlace.everywhere
        case .live, .camera: [.live]
        case .marks: KeyPlace.large.union([.grid])
        case .onSet: [.photo]
        default: []
        }
        return .of(own, [section], at: place)
    }

    var line: KeyMap.Line { KeyMap.Line(title: loc(key: title), parts: shortcuts.map(KeyMap.Line.Part.key), isFixed: true) }
}
