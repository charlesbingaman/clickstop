import Foundation
import Words

/// Which keys do what: the app's own shortcuts and what someone has changed about them.
public struct KeyMap: Sendable {
    /// Only what differs from the app's own shortcuts, so that new versions can bring new ones. An empty list takes all keys away.
    public private(set) var changes: [KeyCommand: [Shortcut]]
    /// What works now, and where.
    private var bindings: [KeyCommand: [KeyBinding]] = [:]
    /// Ready for the arrow keys, which must not wait.
    private var table: [KeyPlace: [Shortcut: KeyCommand]] = [:]
    /// The first keys of those with two.
    private var beginnings: [KeyPlace: Set<KeyStroke>] = [:]
    private var used: Set<KeyStroke> = []
    private var menuKeys: [KeyCommand: KeyStroke] = [:]
    private var usedByMenus: Set<KeyStroke> = []

    public init(_ changes: [KeyCommand: [Shortcut]] = [:]) {
        self.changes = changes
        arrange()
    }

    // MARK: Reading

    /// - Parameter strokes: what was pressed, in all the ways it can be read. The first that means something counts.
    public func command(for strokes: [KeyStroke], in place: KeyPlace) -> KeyCommand? {
        strokes.lazy.compactMap { table[place]?[Shortcut($0)] }.first
    }

    public func command(after first: KeyStroke, for strokes: [KeyStroke], in place: KeyPlace) -> KeyCommand? {
        strokes.lazy.compactMap { table[place]?[Shortcut(first, $0)] }.first
    }

    /// Whether another key may follow and make one shortcut of the two.
    public func begins(with stroke: KeyStroke, in place: KeyPlace) -> Bool { beginnings[place]?.contains(stroke) == true }

    public func isUsed(_ stroke: KeyStroke) -> Bool { used.contains(stroke) }
    /// Whether an item in the menu bar listens for it.
    public func isInMenu(_ stroke: KeyStroke) -> Bool { usedByMenus.contains(stroke) }

    // MARK: Showing

    public func bindings(of command: KeyCommand) -> [KeyBinding] { bindings[command] ?? [] }
    public func shortcuts(for command: KeyCommand) -> [Shortcut] { bindings(of: command).map(\.shortcut) }

    /// The one to name on a button.
    /// - Parameter place: only one that works here.
    public func shortcut(for command: KeyCommand, in place: KeyPlace? = nil) -> Shortcut? {
        bindings(of: command).first { binding in place.map(binding.places.contains) ?? true }?.shortcut
    }

    /// "Series (Q)", for the tip on a button. Without a shortcut only the words.
    public func tip(_ words: String, _ command: KeyCommand, in place: KeyPlace? = nil) -> String {
        shortcut(for: command, in: place).map { "\(words) (\($0.title))" } ?? words
    }

    /// What its item in the menu bar shows and listens for. A key alone would be taken away from text fields.
    public func menuKey(for command: KeyCommand) -> KeyStroke? { menuKeys[command] }

    public func isChanged(_ command: KeyCommand) -> Bool { changes[command] != nil }

    // MARK: Changing

    /// What already uses the keys, so that the new shortcut would not work or take something away.
    public enum Conflict: Hashable, Sendable {
        /// - Parameter shortcut: the one in the way.
        case command(KeyCommand, Shortcut)
        case marking(name: String)
        case fixed(FixedKeys)
        case system

        /// Whether the key can be taken away from there.
        public var canGiveWay: Bool { if case .command = self { true } else { false } }
    }

    /// The key of a marking button, which is set up with the button and not here.
    public struct MarkingKey: Hashable, Sendable {
        public let name: String
        public let key: String
        public let places: Set<KeyPlace>

        public init(name: String, key: String, places: Set<KeyPlace>) { (self.name, self.key, self.places) = (name, key, places) }
    }

    /// - Parameter command: whose shortcut it will be. Nil for the key of a marking button.
    public func conflicts(of shortcut: Shortcut, for command: KeyCommand?, in places: Set<KeyPlace>? = nil, marking: [MarkingKey] = []) -> [Conflict] {
        let places = places ?? command?.places ?? KeyPlace.everywhere
        if shortcut.strokes.contains(where: { FixedKeys.system.contains($0.code) }) { return [.system] }
        let first = shortcut.strokes[0]
        // With Command a key means the same everywhere, or the menu bar would be wrong somewhere.
        let isEverywhere = first.suitsMenus
        func meet(_ other: Set<KeyPlace>) -> Bool { isEverywhere || !other.isDisjoint(with: places) }
        var found = FixedKeys.all.filter { fixed in !fixed.places.isDisjoint(with: places) && fixed.keys.contains(first.code) }.prefix(1).map(Conflict.fixed)
        // The key of a marking button may begin a longer shortcut: the button is put back when the second key comes.
        if command != nil { found += marking.filter { shortcut.single == KeyStroke($0.key) && meet($0.places) }.map { .marking(name: $0.name) } }
        for other in KeyCommand.allCases where other != command {
            for binding in bindings(of: other) where meet(binding.places) {
                let isInTheWay = command == nil ? binding.shortcut == shortcut : binding.shortcut.isInTheWay(of: shortcut)
                if isInTheWay { found.append(.command(other, binding.shortcut)) }
            }
        }
        return found
    }

    /// Gives a command a shortcut and takes it away from the others that have it.
    /// - Parameter old: the one it replaces. Nil adds another.
    public mutating func give(_ shortcut: Shortcut, to command: KeyCommand, insteadOf old: Shortcut? = nil) {
        var own = shortcuts(for: command)
        if let place = old.flatMap({ own.firstIndex(of: $0) }) { own[place] = shortcut } else { own.append(shortcut) }
        for case .command(let other, let theirs) in conflicts(of: shortcut, for: command) {
            set(shortcuts(for: other).filter { $0 != theirs }, for: other)
        }
        // One of its own that begins the same way would come first or never.
        set(own.enumerated().filter { own.firstIndex(of: $0.element) == $0.offset && ($0.element == shortcut || !$0.element.isInTheWay(of: shortcut)) }.map(\.element), for: command)
    }

    public mutating func remove(_ shortcut: Shortcut, from command: KeyCommand) { set(shortcuts(for: command).filter { $0 != shortcut }, for: command) }

    /// Back to the app's own shortcuts, also where another command has them now.
    public mutating func reset(_ command: KeyCommand) {
        changes[command] = nil
        for binding in command.standard {
            for (other, theirs) in changes where theirs.contains(where: { $0.isInTheWay(of: binding.shortcut) }) {
                guard binding.shortcut.strokes[0].suitsMenus || !other.places.isDisjoint(with: binding.places) else { continue }
                changes[other] = theirs.filter { !$0.isInTheWay(of: binding.shortcut) }
            }
        }
        arrange()
    }

    private mutating func set(_ shortcuts: [Shortcut], for command: KeyCommand) {
        changes[command] = shortcuts == command.standard.map(\.shortcut) ? nil : shortcuts
        arrange()
    }

    // MARK: Arranging

    private mutating func arrange() {
        bindings = [:]
        // What someone has chosen goes before what the app brings, also when a new version brings more.
        for command in KeyCommand.allCases {
            guard let own = changes[command] else { continue }
            bindings[command] = own.map { shortcut in
                // A shortcut that was there before stays where it was.
                command.standard.first { $0.shortcut == shortcut } ?? KeyBinding(shortcut: shortcut, places: command.places)
            }
        }
        let chosen = bindings.values.flatMap { $0 }
        for command in KeyCommand.allCases where changes[command] == nil {
            bindings[command] = command.standard.filter { standard in
                !chosen.contains {
                    $0.shortcut.isInTheWay(of: standard.shortcut) && (standard.shortcut.strokes[0].suitsMenus || !$0.places.isDisjoint(with: standard.places))
                }
            }
        }
        (table, beginnings, used) = ([:], [:], [])
        for (command, all) in bindings {
            for binding in all {
                used.formUnion(binding.shortcut.strokes)
                for place in binding.places {
                    table[place, default: [:]][binding.shortcut] = command
                    if binding.shortcut.strokes.count > 1 { beginnings[place, default: []].insert(binding.shortcut.strokes[0]) }
                }
            }
        }
        menuKeys = [:]
        for command in KeyCommand.allCases where command.isInMenu {
            menuKeys[command] = shortcuts(for: command).lazy.compactMap(\.single).first {
                $0.suitsMenus || (KeyCommand.setups.contains(command) && $0.modifiers.contains(.option))
            }
        }
        usedByMenus = Set(menuKeys.values)
    }
}

extension KeyMap: Equatable {
    public static func == (a: KeyMap, b: KeyMap) -> Bool { a.changes == b.changes }
}

extension KeyMap: Codable {
    public init(from decoder: Decoder) throws {
        let saved = try decoder.singleValueContainer().decode([String: [String]].self)
        // A newer or older version may know other commands and keys.
        self.init(saved.reduce(into: [:]) { changes, entry in
            if let command = KeyCommand(rawValue: entry.key) { changes[command] = entry.value.compactMap(Shortcut.init(code:)) }
        })
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(uniqueKeysWithValues: changes.map { ($0.key.rawValue, $0.value.map(\.code)) }))
    }
}

// MARK: Lists

extension KeyMap {
    /// "while culling", for a shortcut that works in fewer places than its command.
    public static func limit(of binding: KeyBinding, for command: KeyCommand) -> String? {
        guard binding.places != command.places else { return nil }
        switch binding.places {
        case [.live]: return loc("in the live view")
        case [.photo]: return loc("beside the live view")
        case [.live, .photo]: return loc("while shooting")
        case [.culling, .card]: return loc("while culling")
        case [.photo, .culling, .card]: return loc("with a photo open")
        default: return nil
        }
    }

    /// A line in a list of shortcuts.
    public struct Line: Hashable, Sendable {
        public enum Part: Hashable, Sendable { case key(Shortcut), word(String) }

        public let title: String
        public let parts: [Part]
        /// Whether it can be changed.
        public let isFixed: Bool

        public init(title: String, parts: [Part], isFixed: Bool = false) { (self.title, self.parts, self.isFixed) = (title, parts, isFixed) }

        /// "S, or ⇧S while culling"
        var text: String {
            var text = ""
            for part in parts {
                switch part {
                case .key(let shortcut): text += (text.isEmpty || text.hasSuffix(" to") ? (text.isEmpty ? "" : " ") : ", ") + shortcut.title
                case .word(let word): text += " \(word)"
                }
            }
            return text
        }
    }

    /// Commands whose keys go on from digit to digit, which are one line as long as they do.
    private static let runs: [(title: String, commands: [KeyCommand])] = [
        (loc("Choose the shooting mode, in the order shown"), KeyCommand.modes), (loc("1 to 5 stars"), Array(KeyCommand.stars.dropFirst())),
        (loc("Red, yellow, green or blue label"), [.red, .yellow, .green, .blue]), (loc("Bring back a saved setup"), KeyCommand.setups),
    ]

    private func run(_ commands: [KeyCommand]) -> (first: Shortcut, last: Shortcut)? {
        let all = commands.map { shortcuts(for: $0) }, strokes = all.compactMap { $0.count == 1 ? $0[0].single : nil }
        guard strokes.count == commands.count, let first = strokes.first, let start = Int(first.key) else { return nil }
        guard strokes.enumerated().allSatisfy({ Int($0.element.key) == start + $0.offset && $0.element.modifiers == first.modifiers }) else { return nil }
        return (all[0][0], all[all.count - 1][0])
    }

    /// What has a key in this section, for Help and the README.
    /// - Parameter onlyMain: leaves out what is listed in another section already.
    public func lines(in section: KeySection, onlyMain: Bool = false) -> [Line] {
        lines(for: KeyCommand.allCases.filter { onlyMain ? $0.sections.first == section : $0.sections.contains(section) })
            + FixedKeys.all.filter { $0.section == section }.map(\.line)
    }

    /// Without those that have no key.
    func lines(for commands: [KeyCommand]) -> [Line] {
        var lines: [Line] = []
        for command in commands {
            if let run = Self.runs.first(where: { $0.commands.contains(command) }), let ends = self.run(run.commands) {
                if command == run.commands.first { lines.append(Line(title: run.title, parts: [.key(ends.first), .word("to"), .key(ends.last)], isFixed: false)) }
                continue
            }
            let line = line(for: command, command.title)
            if !line.parts.isEmpty { lines.append(line) }
        }
        return lines
    }

    func line(for command: KeyCommand, _ title: String) -> Line {
        Line(title: title, parts: bindings(of: command).flatMap { binding -> [Line.Part] in
            [.key(binding.shortcut)] + (Self.limit(of: binding, for: command).map { [.word($0)] } ?? [])
        }, isFixed: false)
    }

    /// The tables for the README, which a test compares, so that they cannot fall behind.
    public var markdown: String {
        KeySection.allCases.map { section in
            let rows = lines(in: section, onlyMain: true).map { "| \($0.title) | \($0.text)\($0.isFixed ? loc(" (always)") : "") |" }
            return "**\(section.rawValue)**\n\n| Action | Keys |\n|---|---|\n" + rows.joined(separator: "\n")
        }
        .joined(separator: "\n\n")
    }
}

extension FixedKeys {
    public var shortcuts: [Shortcut] { keys.compactMap(Shortcut.init(code:)) }
}
