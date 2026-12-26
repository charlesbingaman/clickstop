import Assist
import Cameras
import Foundation
import Manual
import Shortcuts

/// A line in the command box.
public struct BoxRow: Identifiable, Equatable, Sendable {
    public enum Group: String, Sendable {
        case recent = "Recent", examples = "Try", found = ""
    }

    /// No two lines of a list have the same.
    public internal(set) var id: String
    public var title: String
    public var symbol: String
    /// What kind of thing it is, or what it changes: "Now f/5.6".
    public var detail: String?
    /// Several, if a sentence says more than one.
    public var wishes: [Wish]
    public var group = Group.found
    /// What is left out, or why it cannot be done.
    public var note: String?
    public var isPossible = true
    /// Whether the camera is set to this value already.
    public var isNow = false

    /// Whether it was read from a sentence, and not found by its name.
    public internal(set) var isSentence = false

    public var command: KeyCommand? { wishes.count == 1 ? wishes[0].command : nil }
}

/// What the box can offer now. The app fills it in, because it knows the camera and the screen.
public struct BoxStock {
    /// Something with a name that no command has: a setup, an appearance, a page of Settings.
    public struct Entry: Sendable {
        public let id: String, title: String, symbol: String, detail: String
        let match: WordMatch

        /// - Parameter words: what else it is called.
        public init(_ id: String, _ title: String, _ symbol: String, detail: String, words: String = "") {
            (self.id, self.title, self.symbol, self.detail, match) = (id, title, symbol, detail, WordMatch(title, words + " " + detail))
        }
    }

    public struct Warning: Equatable, Sendable {
        public let words: String
        /// Whether nothing at all of it would be done.
        public let isRefusal: Bool

        public init(_ words: String, isRefusal: Bool) { (self.words, self.isRefusal) = (words, isRefusal) }
    }

    public var entries: [Entry] = []
    public var values: [CameraSetting: SettingValue] = [:]
    public var choices: [CameraSetting: [SettingValue]] = [:]
    public var place = KeyPlace.live
    public var isConnected = false
    public var isPossible: (KeyCommand) -> Bool = { _ in true }
    /// Nil if it has no state that could be seen.
    public var isOn: (KeyCommand) -> Bool? = { _ in nil }
    /// What the camera would say to this, if that is known before.
    public var warning: (Wish) -> Warning? = { _ in nil }
    /// How long it takes, for example.
    public var about: (Wish) -> String? = { _ in nil }
    /// What was done last, the newest first.
    public var recent: [BoxMemory] = []

    public init() {}
}

/// Something that was done, to be offered again.
public enum BoxMemory: Codable, Equatable, Sendable {
    case text(String), command(String), entry(String)
}

public struct BoxList: Sendable {
    private static let commands: [(command: KeyCommand, name: CommandName, match: WordMatch)] = KeyCommand.allCases.compactMap { command in
        guard !CommandName.leftOut.contains(command), let name = CommandName.of(command) else { return nil }
        return (command, name, WordMatch(name.title, name.words))
    }
    private static let settings: [(setting: CameraSetting, match: WordMatch)] = CameraSetting.allCases.map { setting in
        let other = CommandName.others[setting]
        return (setting, WordMatch(CommandName.title(of: setting), other?.words ?? CommandName.commands[setting].flatMap(CommandName.of)?.words ?? ""))
    }

    private let help: Handbook.Index

    public init(help: Handbook.Index = Handbook.Index()) { self.help = help }

    /// The best first. Nothing in it was done yet.
    /// - Parameter scope: the setting whose values are listed, once it was chosen.
    public func rows(for text: String, in scope: CameraSetting? = nil, _ stock: BoxStock) -> [BoxRow] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let scope { return values(of: scope, text, stock) }
        guard !text.isEmpty else { return beginning(stock) }
        var sentence = WishReader.read(text)
        let wanted = WordMatch.wanted(text), words = WordMatch.words(text)
        // A command's own name is never read as something else: "Go to Shoot" takes no photo.
        if let own = Self.commands.first(where: { $0.match.title == words && CommandName.settings[$0.command] == nil }), sentence.wishes.first?.command != own.command { sentence = .init() }
        var rows: [BoxRow] = []
        if sentence.isWhole {
            rows.append(row(sentence, text, stock))
            if case .series(let plan) = sentence.wishes[0], sentence.wishes.count == 1, rows[0].isPossible {
                // "Timelapse" alone says too little to start one with the Return key.
                let isBare = words.count <= 2 && !text.contains(where: \.isNumber)
                rows.insert(BoxRow(id: "set up", title: isBare ? "Set it up in the Series panel" : Wish.setUp(plan).words, symbol: "slider.horizontal.3", wishes: [.setUp(plan)]), at: isBare ? 0 : 1)
            }
        }
        let known = Set(rows.compactMap(\.command))
        var found = matches(wanted, stock).filter { found in found.row.command.map { !known.contains($0) } ?? true }
        // What fits badly only distracts from what fits well.
        if let best = found.first?.worth { found.removeAll { $0.worth < best * 0.62 } }
        rows += found.prefix(rows.isEmpty ? 8 : 6).map(\.row)
        if !sentence.isWhole, !sentence.wishes.isEmpty {
            // First only if nothing has this name.
            rows.insert(row(sentence, text, stock), at: (found.first?.worth ?? 0) > 0.6 ? 1 : 0)
        }
        let isQuestion = ["how", "why", "what", "where", "when", "help"].contains(text.lowercased().split(separator: " ").first ?? "")
        // Whoever has typed a whole sentence looks for no page about it.
        let isDone = sentence.isWhole && !isQuestion && words.count > 2
        let pages = text.count > 2 && !isDone ? help.find(text).prefix(isQuestion ? 3 : 1).map { BoxRow(id: "page \($0.id)", title: $0.title, symbol: "questionmark.circle", detail: "Help", wishes: [.page($0.id)]) } : []
        let isFinding = sentence.wishes.contains { if case .find = $0 { true } else { false } }
        let finds = !isFinding && !isDone && text.count > 1 && !isQuestion ? [BoxRow(id: "find", title: "Find photos: \(text)", symbol: "magnifyingglass", detail: "Library", wishes: [.find(text)])] : []
        return rows + pages + finds
    }

    // MARK: Before anything is typed

    private func beginning(_ stock: BoxStock) -> [BoxRow] {
        let recent = stock.recent.prefix(4).enumerated().compactMap { place, memory -> BoxRow? in
            var row: BoxRow?
            switch memory {
            case .text(let text): row = rows(for: text, stock).first
            case .command(let name): row = KeyCommand(rawValue: name).flatMap { command in Self.commands.first { $0.command == command }.map { self.row(command, $0.name, stock) } }
            case .entry(let id): row = stock.entries.first { $0.id == id }.map(self.row)
            }
            row?.group = .recent
            // Several sentences can be among them.
            if let id = row?.id { row?.id = "recent \(place) \(id)" }
            return row
        }
        let texts = switch stock.place {
        case .live where stock.isConnected: ["f8, ISO 100, 1/125", "Focus stack, front to back, 20 photos", "A photo every 10 seconds for an hour", "Turn on focus peaking", "White balance daylight, a bit warmer"]
        case .live, .importing: ["New shoot called Autumn menu", "Show my picks", "Dark", "Connect over Wi-Fi"]
        case .photo, .culling, .card: ["4 stars and next photo", "Compare side by side", "Turn on blown highlights", "Red label"]
        case .grid: ["Show my picks", "Photos with 4 stars or more", "Find red dress", "Copy photos to folder"]
        }
        let done = Set(recent.map(\.title))
        let examples = texts.prefix(recent.count > 2 ? 3 : 5).filter { !done.contains($0) }.map { BoxRow(id: "try \($0)", title: $0, symbol: "text.cursor", wishes: [.type($0)], group: .examples) }
        return recent + examples
    }

    // MARK: A sentence

    private func row(_ sentence: WishReader.Sentence, _ text: String, _ stock: BoxStock) -> BoxRow {
        let wishes = sentence.wishes
        var row = BoxRow(id: "sentence", title: Self.sentence(wishes.map(\.words)), symbol: wishes.count == 1 ? Self.symbol(wishes[0]) : "checklist", detail: now(wishes, stock) ?? (wishes.count == 1 ? stock.about(wishes[0]) : nil), wishes: wishes)
        row.isSentence = true
        if !sentence.unclear.isEmpty { row.note = "Leaves out \(sentence.unclear.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", "))" }
        // One thing that cannot be done now is dim. Of several, the others are done all the same.
        let warnings = wishes.compactMap { obstacle($0, stock) }, refusals = warnings.count(where: \.isRefusal)
        if let first = warnings.first(where: \.isRefusal) ?? warnings.first { (row.note, row.isPossible) = (first.words, refusals < wishes.count) }
        if case .turn(let command, let isOn)? = wishes.first, wishes.count == 1, stock.isOn(command) == isOn { row.note = isOn ? "Already on" : "Already off" }
        return row
    }

    private func obstacle(_ wish: Wish, _ stock: BoxStock) -> BoxStock.Warning? {
        let noCamera = BoxStock.Warning("Needs a camera", isRefusal: true)
        switch wish {
        case .turn(let command, _), .command(let command):
            if !stock.isPossible(command) { return .init(command.obstacle(in: stock.place, isConnected: stock.isConnected), isRefusal: true) }
        case .series: if !stock.isConnected { return noCamera }
        case .orders(let orders): if !stock.isConnected, orders.contains(where: { $0.isSetting || [.shoot, .focus].contains($0) }) { return noCamera }
        default: break
        }
        return stock.warning(wish)
    }

    /// "f8" has a small letter and "ISO" has three large ones. Only the first word of the line begins with a capital.
    public static func sentence(_ parts: [String]) -> String {
        parts.enumerated().map { index, part in
            guard index > 0, let first = part.split(separator: " ").first, first != first.uppercased() || first.count == 1 else { return part }
            return part.prefix(1).lowercased() + part.dropFirst()
        }.joined(separator: ", ")
    }

    /// What the values are before it is done.
    private func now(_ wishes: [Wish], _ stock: BoxStock) -> String? {
        var settings: [CameraSetting] = []
        for case .orders(let orders) in wishes {
            for order in orders {
                switch order {
                case .change(let setting, _), .stops(let setting?, _): if !settings.contains(setting) { settings.append(setting) }
                case .warmth: settings.append(.kelvin)
                default: break
                }
            }
        }
        let values = settings.compactMap { setting in stock.values[setting].map { setting == .iso ? "ISO \($0.name)" : setting == .kelvin && stock.values[.whiteBalance]?.name != "Kelvin" ? stock.values[.whiteBalance]?.name ?? $0.name : $0.name } }
        return values.isEmpty ? nil : "Now " + values.joined(separator: ", ")
    }

    private static func symbol(_ wish: Wish) -> String {
        if let command = wish.command, let name = CommandName.of(command) { return name.symbol }
        switch wish {
        case .series(let plan): return plan.shot == .stack ? "square.stack.3d.down.right" : plan.shot == .single ? "timer" : "camera.badge.clock"
        case .newShoot: return "folder.badge.plus"
        case .find: return "magnifyingglass"
        case .orders(let orders):
            if orders.contains(.shoot) { return "camera" }
            return orders.contains(where: \.isSetting) ? "dial.medium" : "arrow.right.circle"
        case .value: return "dial.medium"
        default: return "arrow.right.circle"
        }
    }

    // MARK: Names

    private func row(_ command: KeyCommand, _ name: CommandName, _ stock: BoxStock) -> BoxRow {
        var row = BoxRow(id: command.rawValue, title: name.title, symbol: name.symbol, detail: command.sections[0].rawValue, wishes: [.command(command)])
        if name.isSwitch, let isOn = stock.isOn(command) { (row.title, row.wishes) = (Wish.turn(command, !isOn).words, [.turn(command, !isOn)]) }
        if !stock.isPossible(command) { (row.isPossible, row.note) = (false, command.obstacle(in: stock.place, isConnected: stock.isConnected)) }
        return row
    }

    private func row(_ entry: BoxStock.Entry) -> BoxRow { BoxRow(id: "entry \(entry.id)", title: entry.title, symbol: entry.symbol, detail: entry.detail, wishes: [.entry(entry.id)]) }

    private func matches(_ wanted: [String], _ stock: BoxStock) -> [(row: BoxRow, worth: Double)] {
        /// A little more for what was done lately.
        func lately(_ memory: BoxMemory) -> Double { stock.recent.firstIndex(of: memory).map { 0.08 / Double($0 + 1) } ?? 0 }
        var all: [(row: BoxRow, worth: Double)] = Self.commands.compactMap { command, name, match in
            // Settings of the camera have their values here.
            guard CommandName.settings[command] == nil, let worth = match.worth(wanted) else { return nil }
            let row = row(command, name, stock)
            return (row, worth + (row.isPossible ? 0.06 : -0.1) + lately(.command(command.rawValue)))
        }
        all += stock.entries.compactMap { entry in entry.match.worth(wanted).map { (row(entry), $0 + 0.03 + lately(.entry(entry.id))) } }
        for (setting, match) in Self.settings {
            let offered = stock.choices[setting] ?? []
            if let worth = match.worth(wanted) {
                var row = BoxRow(id: "choose \(setting.rawValue)", title: CommandName.title(of: setting) + "\u{2026}", symbol: symbol(setting), detail: stock.values[setting].map { "Now \($0.name)" } ?? "Camera", wishes: [.choose(setting)])
                if offered.isEmpty { (row.isPossible, row.note) = (false, !stock.isConnected ? "Needs a camera" : setting == .kelvin ? "Type a number, such as 5200K" : setting == .mode ? "Set on the camera itself" : "Not in this shooting mode") }
                all.append((row, worth + (offered.isEmpty ? 0 : 0.08)))
            }
            all += offered.compactMap { value -> (row: BoxRow, worth: Double)? in worth(value, of: setting, match, wanted).map { (row: self.row(value, setting, stock), worth: $0) } }.sorted { $0.worth > $1.worth }.prefix(4)
        }
        return all.enumerated().sorted { ($0.element.worth, -$0.offset) > ($1.element.worth, -$1.offset) }.map(\.element)
    }

    private func symbol(_ setting: CameraSetting) -> String { CommandName.commands[setting].flatMap(CommandName.of)?.symbol ?? "dial.medium" }

    /// "raw", "drive high speed", "400". At least one word has to be the value itself.
    private func worth(_ value: SettingValue, of setting: CameraSetting, _ match: WordMatch, _ wanted: [String]) -> Double? {
        let own = WordMatch(value.name), isNumber = value.amount != nil
        var hits = 0, sum = 0.0, isNamed = false
        for (place, word) in wanted.enumerated() {
            if isNumber ? own.title.contains(word) : (own.worth([word], isOpen: place == wanted.count - 1) ?? 0) > 0.4 {
                (hits, sum) = (hits + 1, sum + (own.title.contains(word) ? 1 : 0.8))
            } else if match.worth([word], isOpen: false) != nil { (sum, isNamed) = (sum + 0.8, isNamed || match.title.contains(word)) } else { return nil }
        }
        guard hits > 0 else { return nil }
        // A setting that is named, too, counts more than one that only has such a value.
        return sum / Double(wanted.count) * 0.75 + Double(hits) / Double(max(own.title.count, 1)) * 0.1 + (isNamed ? 0.3 : 0)
    }

    // MARK: Values

    private func row(_ value: SettingValue, _ setting: CameraSetting, _ stock: BoxStock, isScoped: Bool = false) -> BoxRow {
        let isNow = stock.values[setting] == value
        return BoxRow(id: "value \(setting.rawValue) \(value.name)", title: isScoped ? value.name : "\(CommandName.title(of: setting)): \(value.name)", symbol: symbol(setting), detail: isScoped ? nil : isNow ? "Now" : "Camera",
                      wishes: [.value(setting, value)], isNow: isNow)
    }

    private func values(of setting: CameraSetting, _ text: String, _ stock: BoxStock) -> [BoxRow] {
        let offered = stock.choices[setting] ?? []
        guard !text.isEmpty else { return offered.map { row($0, setting, stock, isScoped: true) } }
        // What a dial would take for it, and then what looks like it.
        let first = offered.typed(text, in: setting, within: setting == .kelvin ? 100 : 0.34), lower = text.lowercased()
        let rest = offered.filter { $0 != first && ($0.name.lowercased().contains(lower) || WordMatch($0.name).worth(WordMatch.words(text)) != nil) }
        return ([first].compactMap { $0 } + rest).map { row($0, setting, stock, isScoped: true) }
    }
}
