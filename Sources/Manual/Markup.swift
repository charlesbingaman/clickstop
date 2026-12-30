import Foundation
import Shortcuts
import Words

/// Quotes as they are printed. The first of a pair opens, and the next one closes. What is in braces is a key and stays.
func curled(_ text: String) -> String {
    var isOpen = false, isKey = false
    return String(text.map { sign -> Character in
        if sign == "{" || sign == "}" { isKey = sign == "{" }
        if isKey { return sign }
        if sign == "\"" { isOpen.toggle() }
        return sign == "'" ? "\u{2019}" : sign == "\"" ? (isOpen ? "\u{201C}" : "\u{201D}") : sign
    })
}

/// A line of the manual. Keys are commands and not letters, so that everyone reads the keys they have.
///
///     Press {takePhoto}, leave with {=Esc}, and see **Camera > Series** or [Focus](focus).
public struct Line: Hashable, Sendable {
    public enum Part: Hashable, Sendable {
        case text(String), strong(String)
        /// The key that the command has now, here if it is not the same everywhere.
        case key(KeyCommand, KeyPlace?)
        /// Commands whose keys go on from digit to digit: "1 to 9".
        case run([KeyCommand])
        /// A key that always does the same.
        case fixed(Shortcut)
        case link(String, to: String)
    }

    public let parts: [Part]

    static let runs: [String: [KeyCommand]] = [
        "modes": KeyCommand.modes, "setups": KeyCommand.setups, "stars": Array(KeyCommand.stars.dropFirst()), "labels": [.red, .yellow, .green, .blue],
    ]

    /// What it does not understand stays as it is written, where a test finds it.
    public init(_ source: String) {
        var parts: [Part] = [], words = "", rest = Substring(curled(source))
        func add(_ part: Part) {
            if !words.isEmpty { parts.append(.text(words)) }
            words = ""
            parts.append(part)
        }
        /// What is between the signs, if both are there.
        func inside(_ open: String, _ close: String) -> Substring? {
            guard rest.hasPrefix(open), let end = rest.dropFirst(open.count).range(of: close) else { return nil }
            return rest[rest.index(rest.startIndex, offsetBy: open.count)..<end.lowerBound]
        }
        while let first = rest.first {
            if let strong = inside("**", "**") {
                add(.strong(String(strong)))
                rest = rest[strong.endIndex...].dropFirst(2)
            } else if let name = inside("{", "}"), let key = Self.key(name) {
                add(key)
                rest = rest[name.endIndex...].dropFirst()
            } else if let title = inside("[", "]("), let end = rest[title.endIndex...].firstIndex(of: ")") {
                add(.link(String(title), to: String(rest[title.endIndex..<end].dropFirst(2))))
                rest = rest[end...].dropFirst()
            } else {
                words.append(first)
                rest = rest.dropFirst()
            }
        }
        if !words.isEmpty { parts.append(.text(words)) }
        self.parts = parts
    }

    private static func key(_ name: Substring) -> Part? {
        if name.first == "=" { return Shortcut(code: String(name.dropFirst())).map(Part.fixed) }
        if let run = runs[String(name)] { return .run(run) }
        let halves = name.split(separator: "@", maxSplits: 1).map(String.init)
        guard let command = halves.first.flatMap(KeyCommand.init) else { return nil }
        guard halves.count > 1 else { return .key(command, nil) }
        return KeyPlace(rawValue: halves[1]).map { .key(command, $0) }
    }

    /// Without any looks, for searching and for reading aloud.
    /// - Parameter hasSigns: writes keys as on the keyboard, to be read by the eye: "⇧⌘E".
    public func plain(_ keys: KeyMap, hasSigns: Bool = false) -> String {
        func name(_ shortcut: Shortcut) -> String { hasSigns ? shortcut.title : shortcut.words }
        return parts.map { part in
            switch part {
            case .text(let words), .strong(let words), .link(let words, _): words
            case .key(let command, let place): keys.shortcut(for: command, in: place).map(name) ?? loc("a key of your choice")
            case .run(let commands): Self.ends(of: commands, keys).map { loc("\(name($0)) to \(name($1))") } ?? loc("keys of your choice")
            case .fixed(let shortcut): name(shortcut)
            }
        }.joined()
    }

    /// For a file on the web, where only the app's own keys can stand.
    func markdown(_ keys: KeyMap, link: (String) -> String) -> String {
        parts.map { part in
            switch part {
            case .text(let words): words
            case .strong(let words): "**\(words)**"
            case .link(let words, let id): "[\(words)](\(link(id)))"
            case .key(let command, let place): keys.shortcut(for: command, in: place).map { "`\($0.title)`" } ?? "(no key)"
            case .run(let commands): Self.ends(of: commands, keys).map { "`\($0.title)` to `\($1.title)`" } ?? "(no key)"
            case .fixed(let shortcut): "`\(shortcut.title)`"
            }
        }.joined()
    }

    /// The first and the last key. Nil if one of the two is missing.
    public static func ends(of commands: [KeyCommand], _ keys: KeyMap) -> (first: Shortcut, last: Shortcut)? {
        guard let first = commands.first.flatMap({ keys.shortcut(for: $0) }), let last = commands.last.flatMap({ keys.shortcut(for: $0) }) else { return nil }
        return (first, last)
    }

    var commands: [KeyCommand] {
        parts.flatMap { part -> [KeyCommand] in
            switch part {
            case .key(let command, _): [command]
            case .run(let commands): commands
            default: []
            }
        }
    }
    var links: [String] { parts.compactMap { if case .link(_, let id) = $0 { id } else { nil } } }
}

/// A piece of an article, from top to bottom.
public enum Block: Hashable, Sendable {
    case heading(String)
    case text(Line)
    case bullet(Line)
    case step(Int, Line)
    /// A symbol, a few words, and what they mean, as on the page that helps to connect a camera.
    case row(symbol: String, title: Line, Line)
    /// Something good to know, set apart.
    case tip(Line)
    /// Commands with their keys, one below the other.
    case keys([KeyCommand])
    /// A script to copy, line by line as it is written.
    case script(String)

    /// Reads an article. Lines go on until an empty one, or until the next sign:
    ///
    ///     ## Heading        - bullet        1. step        > tip
    ///     @ symbol | A few words | What they mean
    ///     ! takePhoto series
    ///     $ a line of a script
    static func read(_ text: String) -> [Block] {
        var pieces: [String] = []
        var isOpen = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                isOpen = false
            } else if line.hasPrefix("$ "), isOpen, pieces.last?.hasPrefix("$ ") == true {
                pieces[pieces.count - 1] += "\n" + line.dropFirst(2)
            } else if isOpen, !startsAnew(line) {
                pieces[pieces.count - 1] += " " + line
            } else {
                pieces.append(line)
                isOpen = !line.hasPrefix("## ")
            }
        }
        return pieces.map(block)
    }

    private static func startsAnew(_ line: String) -> Bool { ["## ", "- ", "> ", "@ ", "! ", "$ "].contains(where: line.hasPrefix) || number(line) != nil }

    /// "2. Turn the dial" is step 2.
    private static func number(_ line: String) -> (Int, String)? {
        guard let dot = line.firstIndex(of: "."), let number = Int(line[..<dot]), line[dot...].hasPrefix(". ") else { return nil }
        return (number, String(line[dot...].dropFirst(2)))
    }

    private static func block(_ line: String) -> Block {
        if let (number, text) = number(line) { return .step(number, Line(loc(help: text))) }
        let rest = String(line.dropFirst(2))
        switch line.prefix(2) {
        case "##": return .heading(curled(loc(help: String(rest.dropFirst()))))
        case "- ": return .bullet(Line(loc(help: rest)))
        case "> ": return .tip(Line(loc(help: rest)))
        case "$ ": return .script(rest)
        case "! ": return .keys(rest.split(separator: " ").compactMap { KeyCommand(rawValue: String($0)) })
        case "@ ":
            let parts = rest.split(separator: "|", maxSplits: 2).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 3 else { return .text(Line(line)) }
            return .row(symbol: parts[0], title: Line(loc(help: parts[1])), Line(loc(help: parts[2])))
        default: return .text(Line(loc(help: line)))
        }
    }

    var lines: [Line] {
        switch self {
        case .heading, .keys, .script: []
        case .text(let line), .bullet(let line), .step(_, let line), .tip(let line): [line]
        case .row(_, let title, let line): [title, line]
        }
    }

    var commands: [KeyCommand] {
        if case .keys(let commands) = self { return commands }
        return lines.flatMap(\.commands)
    }

    func plain(_ keys: KeyMap) -> String {
        switch self {
        case .heading(let title): title
        case .keys(let commands): commands.map(\.title).joined(separator: ". ")
        case .script(let script): script
        default: lines.map { $0.plain(keys) }.joined(separator: ". ")
        }
    }

    func markdown(_ keys: KeyMap, link: (String) -> String) -> String {
        func text(_ line: Line) -> String { line.markdown(keys, link: link) }
        switch self {
        case .heading(let title): return "#### \(title)"
        case .text(let line): return text(line)
        case .bullet(let line): return "- \(text(line))"
        case .step(let number, let line): return "\(number). \(text(line))"
        case .row(_, let title, let line): return "- **\(text(title))**: \(text(line))"
        case .tip(let line): return "> \(text(line))"
        case .script(let script): return "```applescript\n\(script)\n```"
        case .keys(let commands):
            return "| Action | Keys |\n|---|---|\n" + commands.map { command in
                let all = keys.shortcuts(for: command).map(\.title).joined(separator: ", ")
                return "| \(command.title) | \(all.isEmpty ? "none at first" : all) |"
            }.joined(separator: "\n")
        }
    }

    /// Lists stand close together, and everything else has room.
    public func follows(_ other: Block) -> Bool {
        switch (other, self) {
        case (.bullet, .bullet), (.step, .step), (.row, .row): true
        default: false
        }
    }
}
