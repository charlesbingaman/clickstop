import Assist
import Words
import Cameras
import Foundation
import Manual
import Shortcuts

/// A line in the command box.
public struct BoxRow: Identifiable, Equatable, Sendable {
    /// What stands above the first line of several. Nothing above what was found.
    public struct Group: Hashable, Sendable {
        public let title: String
        public init(_ title: String) { self.title = title }

        public static let recent = Group(loc("Recent")), examples = Group(loc("Try")), found = Group(""), guesses = Group(loc("Not understood. The closest are"))
        /// For what a sentence asks and the app cannot do.
        static let leftOut = Group(loc("Help for what is left out")), manual = Group(loc("From the manual"))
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

    /// Whether it is a passage of the manual, which wants to be read here already.
    public internal(set) var isAnswer = false
    /// Whether it was read from a sentence, and not found by its name.
    public internal(set) var isSentence = false

    public var command: KeyCommand? { wishes.count == 1 ? wishes[0].command : nil }
}

/// What the box can offer now. The app fills it in, because it knows the camera and the screen.
public struct BoxStock {
    /// Something with a name that no command has: a setup, an appearance, a page of Settings.
    public struct Entry: Sendable {
        public let id: String, title: String, symbol: String, detail: String
        /// Nil if it is only done, and has no state.
        public let isOn: Bool?
        /// If it takes a number: "overlay opacity 50%".
        public let percent: ClosedRange<Double>?
        /// Why it cannot be done now.
        public private(set) var obstacle: String?
        let match: WordMatch
        /// Whole phrases that mean this and nothing else.
        let says: [String]
        let key: String
        var name: BoxName { BoxName(id, title) }

        /// - Parameters:
        ///   - words: what else it is called, to be found by.
        ///   - says: how someone asks for just this.
        public init(_ id: String, _ title: String, _ symbol: String, detail: String, words: String = "", says: [String] = [], isOn: Bool? = nil, percent: ClosedRange<Double>? = nil, obstacle: String? = nil) {
            (self.id, self.title, self.symbol, self.detail, self.isOn, self.percent, self.obstacle) = (id, title, symbol, detail, isOn, percent, obstacle)
            match = WordMatch(title, ([words] + says + [detail]).joined(separator: " "))
            key = Lexicon.key(title)
            // "Stop showing new photos" has the word already.
            self.says = Array(Set((says + (isOn == nil ? [] : says.filter { $0.hasPrefix("show ") }.map { String($0.dropFirst(5)) })).map(Lexicon.key))).filter { !$0.isEmpty }
        }

        public func with(obstacle: String) -> Entry {
            var new = self
            new.obstacle = obstacle
            return new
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
    /// Why it opens the window that sells the full version, in place of doing something. Nil if it does not.
    public var locked: (KeyCommand) -> String? = { _ in nil }
    /// Nil if it has no state that could be seen.
    public var isOn: (KeyCommand) -> Bool? = { _ in nil }
    /// What the camera would say to this, if that is known before.
    public var warning: (Wish) -> Warning? = { _ in nil }
    /// How long it takes, for example.
    public var about: (Wish) -> String? = { _ in nil }
    /// What was done last, the newest first.
    public var recent: [BoxMemory] = []

    public init() {}

    /// For what is typed now.
    public var lexicon: Lexicon { lexicon(hasPhoto: [.photo, .culling].contains(place)) }

    func lexicon(hasPhoto: Bool) -> Lexicon {
        Lexicon(entries, choices, isConnected: isConnected, hasPhoto: hasPhoto, states: Dictionary(uniqueKeysWithValues: KeyCommand.allCases.compactMap { command in
            CommandName.of(command)?.isSwitch == true ? isOn(command).map { (command, $0) } : nil
        }))
    }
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
        if text.hasPrefix("?") || Self.asksForAll.contains(Lexicon.key(text)) { return everything(stock, about: text.hasPrefix("?") ? String(text.dropFirst()) : "") }
        if Self.asksAgain.contains(Lexicon.key(text)), let last = beginning(stock).first(where: { $0.group == .recent }) {
            var row = last
            row.group = .found
            return [row]
        }
        let lexicon = stock.lexicon
        var sentence = WishReader.read(text, lexicon)
        let wanted = WordMatch.wanted(text), words = WordMatch.words(text)
        // A command's own name is never read as something else: "Go to Shoot" takes no photo.
        if let own = Self.commands.first(where: { $0.match.title == words && CommandName.settings[$0.command] == nil }), sentence.wishes.first?.command != own.command { sentence = .init() }
        // "Can I start a timelapse" starts none, and half a question is no order, but "can you take a photo" is only polite.
        let isQuestion = Handbook.Index.isQuestion(text)
        if isQuestion, !["can you", "could you", "will you"].contains(words.prefix(2).joined(separator: " ")), !sentence.isWhole || sentence.wishes.contains(where: \.takesPhotos) { sentence = .init() }
        // A setting has its list of values, not a sentence about one that the camera does not offer.
        if case .choose(let setting)? = sentence.wishes.first, stock.choices[setting]?.isEmpty != false, !stock.isConnected { sentence = .init() }
        var rows: [BoxRow] = []
        if sentence.isWhole {
            rows.append(row(sentence, text, stock))
            if case .series(let plan) = sentence.wishes[0], sentence.wishes.count == 1, rows[0].isPossible {
                // "Timelapse" alone says too little to start one with the Return key.
                let isBare = words.count <= 2 && !text.contains(where: \.isNumber)
                rows.insert(BoxRow(id: "set up", title: isBare ? loc("Set it up in the Series panel") : Wish.setUp(plan).words, symbol: "slider.horizontal.3", wishes: [.setUp(plan)]), at: isBare ? 0 : 1)
            }
        }
        let known = Set(rows.compactMap(\.command)), done = sentence.isWhole ? sentence.wishes : []
        var found = matches(wanted, stock).filter { found in (found.row.command.map { !known.contains($0) } ?? true) && found.row.wishes.first?.subject != done.first?.subject }
        // What fits badly only distracts from what fits well.
        if let best = found.first?.worth { found.removeAll { $0.worth < best * 0.62 } }
        rows += found.prefix(rows.isEmpty ? 8 : 6).map(\.row)
        if !sentence.isWhole, !sentence.wishes.isEmpty {
            // First only if nothing has this name.
            rows.insert(row(sentence, text, stock), at: (found.first?.worth ?? 0) > 0.6 ? 1 : 0)
        }
        // Whoever has typed a whole sentence looks for no page about it.
        let isDone = sentence.isWhole && (!isQuestion || words.count > 2)
        var hits = text.count > 2 && !isDone && sentence.unclear.isEmpty ? isQuestion ? help.search(text, atMost: 3) : help.find(text).map { Handbook.Index.Hit($0) } : []
        if hits.isEmpty, rows.isEmpty, words.count > 1 { hits = help.answers(to: text, isSure: true).map { Handbook.Index.Hit($0) } }
        var pages = hits.prefix(isQuestion || rows.isEmpty ? 3 : 1).map(Self.row)
        for part in sentence.unclear.prefix(3) {
            if var answer = help.answers(to: part, atMost: 1, isSure: true).first.map({ Self.row(.init($0)) }), !pages.contains(where: { $0.id == answer.id }) {
                answer.group = .leftOut
                pages.append(answer)
            }
        }
        let isFinding = sentence.wishes.contains { if case .find = $0 { true } else { false } }
        let finds = !isFinding && !isDone && text.count > 1 && !isQuestion ? [BoxRow(id: "find", title: loc("Find photos: \(text)"), symbol: "magnifyingglass", detail: loc("Library"), wishes: [.find(text)])] : []
        // In the library, words that are nothing else are looked for in the photos.
        // "A stop brighter" on an open photo can also be meant for the next one.
        if lexicon.hasPhoto, stock.place == .photo, stock.isConnected, sentence.wishes.contains(where: { if case .edit = $0 { true } else { false } }) {
            let camera = WishReader.read(text, stock.lexicon(hasPhoto: false))
            if camera.isWhole, camera != sentence, !camera.wishes.contains(where: { if case .edit = $0 { true } else { false } }) {
                var row = row(camera, text, stock)
                (row.id, row.title, row.isSentence) = ("camera", loc("On the camera: \(row.title)"), false)
                rows.insert(row, at: min(1, rows.count))
            }
        }
        if rows.isEmpty, words.count > 1, stock.place != .grid { rows = guesses(wanted, stock).filter { !WishReader.isRefused(text) || !$0.wishes.contains(where: \.takesPhotos) } }
        // To ask how something is done is not to ask for it, so the Return key opens the answer.
        guard isQuestion, !sentence.isWhole, sentence.wishes.isEmpty else { return rows + pages + finds }
        if pages.isEmpty { return [BoxRow(id: "no answer", title: loc("The manual has no answer to this"), symbol: "questionmark.circle", wishes: [.page("")], note: loc("Ask in other words, or look through its pages"))] + rows.filter { $0.group != .guesses }.prefix(3) }
        for place in pages.indices { pages[place].group = .manual }
        // What fits only by a word or two adds nothing to an answer.
        return pages + rows.filter { $0.group != .guesses }.prefix(3)
    }

    private static func row(_ hit: Handbook.Index.Hit) -> BoxRow {
        guard let answer = hit.answer else { return BoxRow(id: "page \(hit.id)", title: hit.article.title, symbol: "questionmark.circle", detail: loc("Help"), wishes: [.page(hit.id)]) }
        var row = BoxRow(id: "page \(answer.id)", title: answer.title, symbol: "questionmark.circle", detail: answer.title == answer.article.title ? loc("Help") : answer.article.title, wishes: [.page(answer.id)], note: answer.text)
        row.isAnswer = true
        return row
    }

    /// What only some of the words fit. None of it is chosen, so that the Return key does nothing that nobody asked for.
    private func guesses(_ wanted: [String], _ stock: BoxStock) -> [BoxRow] {
        var all: [(row: BoxRow, worth: Double)] = Self.commands.compactMap { command, name, match in
            CommandName.settings[command] == nil ? match.share(wanted).map { (row(command, name, stock), $0) } : nil
        }
        all += stock.entries.compactMap { entry in entry.match.share(wanted).map { (row(entry), $0) } }
        all += Self.settings.compactMap { setting, match in match.share(wanted).map { (row(setting, stock), $0) } }
        let best = all.map(\.worth).max() ?? 0
        return all.enumerated().filter { $0.element.worth > best * 0.8 }.sorted { ($0.element.worth, -$0.offset) > ($1.element.worth, -$1.offset) }.prefix(4).map {
            var row = $0.element.row
            row.group = .guesses
            return row
        }
    }

    // MARK: Everything

    private static let asksAgain: Set<String> = ["again", "repeat", "repeat that", "repeat it", "repeat last", "do that again", "do it again", "same again", "once again", "last command", "repeat last command", "one time again"]
    private static let asksForAll: Set<String> = Set(["what can i type", "what can i say", "what can i do", "what can i do here", "what can you do", "commands", "all commands", "command list", "list commands", "list all commands", "show all commands", "everything", "everything you can type", "options", "what is possible"].map(Lexicon.key))

    /// How to say things, and then all there is by its place in the app.
    /// - Parameter about: only what this fits.
    private func everything(_ stock: BoxStock, about: String) -> [BoxRow] {
        let wanted = WordMatch.wanted(about)
        func isWanted(_ match: WordMatch) -> Bool { wanted.isEmpty || match.worth(wanted) != nil }
        func grouped(_ row: BoxRow, _ title: String) -> BoxRow {
            var row = row
            (row.group, row.detail) = (.init(title), nil)
            return row
        }
        var all: [BoxRow] = []
        // Whole sentences are read in English only.
        if wanted.isEmpty, WordTable.shared.isEnglish {
            for (title, texts) in ([.photo, .culling].contains(stock.place) ? Self.photoSayings : []) + Self.sayings { all += texts.map { BoxRow(id: "say \($0)", title: $0, symbol: "text.cursor", wishes: [.type($0)], group: .init(title)) } }
        }
        if stock.isConnected || !wanted.isEmpty {
            all += Self.settings.filter { isWanted($0.match) }.map { row($0.setting, stock) }.map { row in
                var row = grouped(row, loc("Values on the Camera"))
                row.detail = stock.values.first { "choose \($0.key.rawValue)" == row.id }.map { loc("Now \($0.value.title)") }
                return row
            }
        }
        for section in KeySection.allCases {
            all += Self.commands.filter { CommandName.settings[$0.command] == nil && $0.command.sections[0] == section && isWanted($0.match) }.map { grouped(row($0.command, $0.name, stock), loc(key: section.rawValue)) }
        }
        var places: [String] = []
        for entry in stock.entries where !places.contains(entry.detail) { places.append(entry.detail) }
        for place in places { all += stock.entries.filter { $0.detail == place && isWanted($0.match) }.map { grouped(row($0), place) } }
        return all
    }

    /// Each shows another thing that can be said, and is understood as it stands.
    static let sayings: [(title: String, texts: [String])] = [
        ("Several Things at Once", ["f8, ISO 100, 1/125", "RAW, f11 and hide the grid", "Turn on peaking and histogram"]),
        ("In Your Own Words", ["Two stops darker", "A bit warmer", "Wide open", "Open up a third of a stop", "Set everything to auto"]),
        ("Series", ["Focus stack, front to back, 20 photos", "Bracket 5 photos, 1 stop apart", "A photo every 10 seconds for an hour", "Take a photo in 10 seconds", "2 minute exposure"]),
        ("Shoots and Photos", ["New shoot called Autumn menu, ISO 100", "New set called Pears", "4 stars and next photo", "Show my picks", "Photos from today over ISO 800"]),
    ]

    /// The same, while a photo is large on screen.
    static let photoSayings: [(title: String, texts: [String])] = [("The Photo on Screen", ["A stop brighter", "Exposure +1.3 and 5600 kelvin", "A bit warmer", "Tint +10", "Crop to 4:5", "Reset white balance", "Same look for all photos"])]

    // MARK: Before anything is typed

    private func beginning(_ stock: BoxStock) -> [BoxRow] {
        let recent = stock.recent.prefix(4).enumerated().compactMap { place, memory -> BoxRow? in
            var row: BoxRow?
            switch memory {
            case .text(let text): row = rows(for: text, stock).first
            case .command(let name): row = KeyCommand(rawValue: name).flatMap { command in Self.commands.first { $0.command == command }.map { self.row(command, $0.name, stock) } }
            case .entry(let id): row = stock.entries.first { $0.id == id }.map { self.row($0) }
            }
            row?.group = .recent
            // Several sentences can be among them.
            if let id = row?.id { row?.id = "recent \(place) \(id)" }
            return row
        }
        let texts = switch stock.place {
        case _ where !WordTable.shared.isEnglish: stock.place == .live && stock.isConnected ? ["f8, ISO 100, 1/125"] : []
        case .live where stock.isConnected: ["f8, ISO 100, 1/125", "Focus stack, front to back, 20 photos", "A photo every 10 seconds for an hour", "Turn on focus peaking", "White balance daylight, a bit warmer"]
        case .live, .importing: ["New shoot called Autumn menu", "Show my picks", "Dark", "Connect over Wi-Fi"]
        case .photo, .culling: ["4 stars and next photo", "A stop brighter and a bit warmer", "Crop to 4:5", "Compare side by side"]
        case .card: ["4 stars and next photo", "Compare side by side", "Turn on blown highlights", "Red label"]
        case .grid: ["Show my picks", "Photos with 4 stars or more", "Find red dress", "Copy photos to folder"]
        }
        let done = Set(recent.map(\.title))
        let examples = texts.prefix(recent.count > 2 ? 2 : 4).filter { !done.contains($0) }.map { BoxRow(id: "try \($0)", title: $0, symbol: "text.cursor", wishes: [.type($0)], group: .examples) }
        let all = BoxRow(id: "everything", title: loc("Everything you can type"), symbol: "list.bullet", wishes: [.type("?")], group: .examples)
        return recent + examples + [all]
    }

    // MARK: A sentence

    private func row(_ sentence: WishReader.Sentence, _ text: String, _ stock: BoxStock) -> BoxRow {
        let wishes = sentence.wishes
        var row = BoxRow(id: "sentence", title: Self.sentence(wishes.map { if case .setUp(let plan) = $0 { loc("Set up: \(SeriesWords.words(for: plan))") } else { $0.words } }), symbol: wishes.count == 1 ? Self.symbol(wishes[0], stock) : "checklist", detail: now(wishes, stock) ?? (wishes.count == 1 ? stock.about(wishes[0]) : nil), wishes: wishes)
        row.isSentence = true
        row.note = Self.leftOut(sentence)
        // One thing that cannot be done now is dim. Of several, the others are done all the same.
        let warnings = wishes.compactMap { obstacle($0, stock) }, refusals = warnings.count(where: \.isRefusal)
        if let first = warnings.first(where: \.isRefusal) ?? warnings.first {
            row.isPossible = refusals < wishes.count
            // Of several, it says which one is not done.
            let refused = wishes.count > 1 ? wishes.first { obstacle($0, stock)?.isRefusal == true } : nil
            row.note = [row.note, refused.map { loc("Leaves out \u{201C}\($0.words)\u{201D}: \(first.words)") } ?? first.words].compactMap { $0 }.joined(separator: ". ")
        }
        if case .turn(let command, let isOn)? = wishes.first, wishes.count == 1, stock.isOn(command) == isOn { row.note = isOn ? loc("Already on") : loc("Already off") }
        if case .turnEntry(let name, let isOn)? = wishes.first, wishes.count == 1, stock.entries.first(where: { $0.id == name.id })?.isOn == isOn { row.note = isOn ? loc("Already on") : loc("Already off") }
        if case .choose(let setting)? = wishes.first, row.isPossible {
            row.title += "\u{2026}"
            // Most lenses have a switch for it, and then the camera leaves it out.
            row.note = setting == .focusMode ? loc("Not offered now. Look for a switch on the lens") : loc("The camera does not offer this now")
            row.isPossible = stock.choices[setting]?.isEmpty == false
        }
        return row
    }

    /// What is not done, and what that means for the photos.
    private static func leftOut(_ sentence: WishReader.Sentence) -> String? {
        let parts = sentence.unclear.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")
        let photos = !sentence.holdsBack ? nil : sentence.wishes.contains { if case .setUp = $0 { true } else { false } } ? loc("it is only set up, and you start it") : loc("no photo is taken")
        if parts.isEmpty { return photos.map { $0.prefix(1).uppercased() + $0.dropFirst() } }
        return photos.map { loc("Leaves out \(parts), so \($0)") } ?? loc("Leaves out \(parts)")
    }

    private func obstacle(_ wish: Wish, _ stock: BoxStock) -> BoxStock.Warning? {
        let noCamera = BoxStock.Warning(loc("Needs a camera"), isRefusal: true)
        switch wish {
        case .turn(let command, _), .command(let command):
            if let locked = stock.locked(command) { return .init(locked, isRefusal: false) }
            if !stock.isPossible(command) { return .init(command.obstacle(in: stock.place, isConnected: stock.isConnected), isRefusal: true) }
        case .edit: if ![.photo, .culling].contains(stock.place) { return .init(stock.place == .card ? loc("Import the photo first") : loc("Open a photo first"), isRefusal: true) }
        case .series: if !stock.isConnected { return noCamera }
        case .value, .choose: if !stock.isConnected { return noCamera }
        case .entry(let name), .turnEntry(let name, _), .amount(let name, _):
            if let obstacle = stock.entries.first(where: { $0.id == name.id })?.obstacle { return .init(obstacle, isRefusal: true) }
        case .orders(let orders): if !stock.isConnected, orders.contains(where: { $0.isSetting || [.shoot, .focus].contains($0) }) { return noCamera }
        default: break
        }
        return stock.warning(wish)
    }

    /// "f8" has a small letter and "ISO" has three large ones. Only the first word of the line begins with a capital.
    public static func sentence(_ parts: [String]) -> String {
        parts.enumerated().map { index, part in
            let words = part.split(separator: " ")
            guard WordTable.shared.isEnglish, index > 0, let first = words.first, first != first.uppercased() || first.count == 1 else { return part }
            // "Dark Appearance" is a name, and "dark Appearance" would be nothing.
            if words.count > 1, words[1].count > 1, words[1].first?.isUppercase == true, words[1] != words[1].uppercased() { return part }
            return part.prefix(1).lowercased() + part.dropFirst()
        }.joined(separator: ", ")
    }

    /// What the values are before it is done.
    private func now(_ wishes: [Wish], _ stock: BoxStock) -> String? {
        var settings: [CameraSetting] = []
        for wish in wishes {
            if case .value(let setting, _) = wish { settings.append(setting) }
            guard case .orders(let orders) = wish else { continue }
            for order in orders {
                switch order {
                case .change(let setting, _), .stops(let setting?, _): if !settings.contains(setting) { settings.append(setting) }
                case .warmth: settings.append(.kelvin)
                default: break
                }
            }
        }
        let values = settings.compactMap { setting in stock.values[setting].map { setting == .iso ? "ISO \($0.title)" : setting == .kelvin && stock.values[.whiteBalance]?.name != "Kelvin" ? stock.values[.whiteBalance]?.title ?? $0.title : $0.title } }
        return values.isEmpty ? nil : loc("Now \(values.joined(separator: ", "))")
    }

    private static func symbol(_ wish: Wish, _ stock: BoxStock) -> String {
        if let name = wish.entry { return stock.entries.first { $0.id == name.id }?.symbol ?? "arrow.right.circle" }
        if case .edit(let edit) = wish { return edit.symbol }
        if let command = wish.command, let name = CommandName.of(command) { return name.symbol }
        switch wish {
        case .series(let plan): return plan.shot == .stack ? "square.stack.3d.down.right" : plan.shot == .single ? "timer" : "camera.badge.clock"
        case .newShoot: return "folder.badge.plus"
        case .find: return "magnifyingglass"
        case .orders(let orders):
            if orders.contains(.shoot) { return "camera" }
            return orders.contains(where: \.isSetting) ? "dial.medium" : "arrow.right.circle"
        case .value(let setting, _), .choose(let setting): return CommandName.commands[setting].flatMap(CommandName.of)?.symbol ?? "dial.medium"
        case .saveSetup: return "bookmark"
        default: return "arrow.right.circle"
        }
    }

    // MARK: Names

    private func row(_ command: KeyCommand, _ name: CommandName, _ stock: BoxStock) -> BoxRow {
        var row = BoxRow(id: command.rawValue, title: name.title, symbol: name.symbol, detail: command.sections[0].title, wishes: [.command(command)])
        if name.isSwitch, let isOn = stock.isOn(command) { (row.title, row.wishes) = (Wish.turn(command, !isOn).words, [.turn(command, !isOn)]) }
        if let locked = stock.locked(command) { row.note = locked } else if !stock.isPossible(command) { (row.isPossible, row.note) = (false, command.obstacle(in: stock.place, isConnected: stock.isConnected)) }
        return row
    }

    private func row(_ entry: BoxStock.Entry) -> BoxRow {
        var row = BoxRow(id: "entry \(entry.id)", title: entry.title, symbol: entry.symbol, detail: entry.detail, wishes: [.entry(entry.name)])
        if let isOn = entry.isOn { row.wishes = [.turnEntry(entry.name, !isOn)]; row.title = row.wishes[0].words }
        // It goes on in the box, where the number is still missing.
        if entry.percent != nil { (row.title, row.wishes) = ("\(entry.title)\u{2026}", [.type("\(entry.title) ")]) }
        if let obstacle = entry.obstacle { (row.note, row.isPossible) = (obstacle, false) }
        return row
    }

    /// Goes on with its values.
    private func row(_ setting: CameraSetting, _ stock: BoxStock) -> BoxRow {
        var row = BoxRow(id: "choose \(setting.rawValue)", title: CommandName.title(of: setting) + "\u{2026}", symbol: symbol(setting), detail: stock.values[setting].map { loc("Now \($0.title)") } ?? loc("Camera"), wishes: [.choose(setting)])
        if stock.choices[setting]?.isEmpty != false { (row.isPossible, row.note) = (false, !stock.isConnected ? loc("Needs a camera") : setting == .kelvin ? loc("Type a number, such as 5200K") : setting == .mode ? loc("Set on the camera itself") : loc("Not in this shooting mode")) }
        return row
    }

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
                all.append((row(setting, stock), worth + (offered.isEmpty ? 0 : 0.08)))
            }
            all += offered.compactMap { value -> (row: BoxRow, worth: Double)? in worth(value, of: setting, match, wanted).map { (row: self.row(value, setting, stock), worth: $0) } }.sorted { $0.worth > $1.worth }.prefix(4)
        }
        return all.enumerated().sorted { ($0.element.worth, -$0.offset) > ($1.element.worth, -$1.offset) }.map(\.element)
    }

    private func symbol(_ setting: CameraSetting) -> String { CommandName.commands[setting].flatMap(CommandName.of)?.symbol ?? "dial.medium" }

    /// "raw", "drive high speed", "400". At least one word has to be the value itself.
    private func worth(_ value: SettingValue, of setting: CameraSetting, _ match: WordMatch, _ wanted: [String]) -> Double? {
        let own = WordMatch(WordTable.shared.isEnglish ? value.name : "\(value.title) \(value.name)"), isNumber = value.amount != nil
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
        return BoxRow(id: "value \(setting.rawValue) \(value.name)", title: isScoped ? value.title : loc("\(CommandName.title(of: setting)): \(value.title)"), symbol: symbol(setting), detail: isScoped ? nil : isNow ? loc("Now") : loc("Camera"),
                      wishes: [.value(setting, value)], isNow: isNow)
    }

    private func values(of setting: CameraSetting, _ text: String, _ stock: BoxStock) -> [BoxRow] {
        let offered = stock.choices[setting] ?? []
        guard !text.isEmpty else { return offered.map { row($0, setting, stock, isScoped: true) } }
        // What a dial would take for it, and then what looks like it.
        let first = offered.typed(text, in: setting, within: setting == .kelvin ? 100 : 0.34), lower = text.lowercased()
        let rest = offered.filter { $0 != first && ($0.name.lowercased().contains(lower) || $0.title.lowercased().contains(lower) || WordMatch($0.name).worth(WordMatch.words(text)) != nil) }
        return ([first].compactMap { $0 } + rest).map { row($0, setting, stock, isScoped: true) }
    }
}
