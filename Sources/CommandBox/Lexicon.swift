import Cameras
import Foundation
import Shortcuts

/// Everything that has a name now, looked up by exactly how it is said: "raw", "hide the grid", "overlay opacity 50%", "go to set Red shoes".
/// What means two things here is left to the list, where both stand.
public struct Lexicon: Sendable {
    enum Target: Equatable, Sendable {
        case command(KeyCommand)
        case off(KeyCommand)
        case entry(BoxName, isOn: Bool?, percent: ClosedRange<Double>?)
        /// Nil if the camera does not offer it now.
        case value(CameraSetting, SettingValue?)
    }

    /// Phrases that mean this and nothing else, and names, which other rules may read first.
    private var phrases: [String: [Target]]
    private var names: [String: [Target]]
    /// Whether a photo is large on screen. Then "a stop brighter" is about that, and not about the camera.
    let hasPhoto: Bool
    private let isOn: @Sendable (KeyCommand) -> Bool?

    /// Only the app's own commands.
    public static let commands = Lexicon()

    private init() {
        (phrases, names, hasPhoto, isOn) = ([:], [:], false, { _ in nil })
        for (command, says) in Phrases.commands { for text in says { add(text, .command(command), to: \.phrases) } }
        for (command, says) in Phrases.turningOff { for text in says { add(text, .off(command), to: \.phrases) } }
        for command in KeyCommand.allCases where !CommandName.leftOut.contains(command) && CommandName.settings[command] == nil {
            if let name = CommandName.of(command) { for title in Set([name.title, name.english]) { add(title, .command(command), to: \.names) } }
        }
    }

    /// - Parameter states: whether each switch is on.
    init(_ entries: [BoxStock.Entry], _ choices: [CameraSetting: [SettingValue]], isConnected: Bool, hasPhoto: Bool, states: [KeyCommand: Bool]) {
        self.hasPhoto = hasPhoto
        (phrases, names) = (Self.commands.phrases, Self.commands.names)
        isOn = { states[$0] }
        for entry in entries {
            let target = Target.entry(entry.name, isOn: entry.isOn, percent: entry.percent)
            for key in entry.says { phrases[key, default: []].append(target) }
            // Two setups with the same name are both in the list.
            names[entry.key, default: []].append(target)
        }
        if isConnected {
            for phrase in Phrases.values {
                let target = Target.value(phrase.setting, phrase.pick(from: choices[phrase.setting] ?? []))
                for text in phrase.says { phrases[Self.key(text), default: []].append(target) }
            }
        }
        for (setting, offered) in choices {
            for value in offered where value.amount == nil { for (title, name) in Set([value.name, value.title]).flatMap({ name in CommandName.names(of: setting).map { ($0, name) } }) {
                let target = Target.value(setting, value)
                // "On" and "Standard" say nothing without their setting.
                if !["on", "off", "auto", "standard", "normal", "none"].contains(value.name.lowercased()) { add(name, target, to: \.names) }
                for text in ["\(title) \(name)", "\(name) \(title)", "\(title) to \(name)"] { add(text, target, to: \.names) }
            } }
        }
    }

    private mutating func add(_ text: String, _ target: Target, to part: WritableKeyPath<Lexicon, [String: [Target]]>) {
        let key = Self.key(text)
        if !key.isEmpty, self[keyPath: part][key]?.contains(target) != true { self[keyPath: part][key, default: []].append(target) }
    }

    private static let articles: Set<String> = ["the", "my", "a", "an", "please", "me", "our", "your", "now"]

    static func key(_ text: String) -> String {
        // "RAW+JPEG", "RAW + JPEG" and "raw plus jpeg" are one thing, but "High+" is not "High".
        let text = text.replacingOccurrences(of: #"(?<=[A-Za-z])\s*\+\s*(?=[A-Za-z])"#, with: " plus ", options: .regularExpression)
        return key(WordMatch.words(text))
    }

    private static func key(_ words: [String]) -> String {
        // "4x5" and "4 by 5"
        words.filter { !articles.contains($0) }.joined(separator: " ").replacingOccurrences(of: #"(\d)(x| by |/)(?=\d)"#, with: "$1:", options: .regularExpression)
    }

    // MARK: Reading

    static let on: [[String]] = [["turn", "on"], ["switch", "on"], ["enable"], ["activate"], ["show"], ["display"], ["with"], ["use"], ["start"], ["always"], ["put", "on"], ["bring", "back"], ["bring", "up"]]
    static let off: [[String]] = [["turn", "off"], ["switch", "off"], ["disable"], ["deactivate"], ["hide"], ["no"], ["remove"], ["stop", "showing"], ["stop"], ["close"], ["without"], ["get", "rid", "of"], ["no", "more"], ["clear"],
                                  ["don't", "show"], ["dont", "show"], ["do", "not", "show"], ["never", "show"], ["don't"], ["dont"], ["do", "not"], ["never"]]
    private static let going: [[String]] = [["go", "to"], ["go", "back", "to"], ["back", "to"], ["switch", "to"], ["change", "to"], ["switch"], ["change"], ["open"], ["show"], ["use"], ["choose"], ["select"], ["load"], ["set"], ["set", "to"], ["make", "it"], ["apply"], ["start"], ["put", "on"], ["run"],
                                            ["do"], ["i", "want"], ["i", "want", "to"], ["can", "you"], ["let's"], ["continue"], ["continue", "with"], ["return", "to"], ["jump", "to"], ["shoot", "in"], ["shoot", "with"], ["set", "camera", "to"], ["put", "camera", "in"], ["set", "it", "to"], ["switch", "camera", "to"], ["turn", "on"]]

    /// The word that turns something on or off, before or after its name, and the rest.
    static func turned(_ all: [String]) -> (isOn: Bool, rest: [String])? {
        let words = all.filter { !articles.contains($0) }
        func lead(_ leads: [[String]]) -> [String]? { leads.filter { words.count > $0.count && words.starts(with: $0) }.max { $0.count < $1.count } }
        let (onLead, offLead) = (lead(on), lead(off))
        if let found = [onLead, offLead].compactMap({ $0 }).max(by: { $0.count < $1.count }) { return (found == onLead, Array(words.dropFirst(found.count))) }
        guard let last = words.last, words.count > 1, last == "on" || last == "off" else { return nil }
        let rest = words.dropLast()
        return (last == "on", Array(["turn", "switch", "put"].contains(rest.first ?? "") && rest.count > 1 ? rest.dropFirst() : rest))
    }

    /// - Parameter isExact: only phrases that mean nothing else. Otherwise names, too.
    func wish(_ text: String, isExact: Bool) -> Wish? {
        let whole = Self.key(text)
        guard !whole.isEmpty else { return nil }
        func one(_ key: String) -> Target? {
            // A phrase beats a name, so that "portrait" as a name of three things is no phrase for one of them.
            if let found = phrases[key] { return found.count == 1 ? found[0] : nil }
            guard !isExact, let found = names[key], found.count == 1 else { return nil }
            return found[0]
        }
        if let target = one(whole), let wish = plain(target) { return wish }
        let words = whole.split(separator: " ").map(String.init)
        if let (isOn, rest) = Self.turned(words) {
            // Its name is enough with such a word before it, and only something with a state can be turned off.
            let key = rest.joined(separator: " "), found = (phrases[key] ?? []) + (names[key] ?? [])
            let switches = found.compactMap { target -> Wish? in
                switch target {
                case .command(let command): CommandName.of(command)?.isSwitch == true ? .turn(command, isOn) : nil
                case .entry(let name, let state, _): state == nil ? nil : .turnEntry(name, isOn)
                case .value, .off: nil
                }
            }.reduce(into: [Wish]()) { if !$0.contains($1) { $0.append($1) } }
            if switches.count == 1 { return switches[0] }
        }
        if let lead = Self.going.filter({ words.count > $0.count && words.starts(with: $0) }).max(by: { $0.count < $1.count }) {
            let key = words.dropFirst(lead.count).joined(separator: " ")
            if let target = one(key) ?? (isExact ? names[key].flatMap { $0.count == 1 ? $0[0] : nil } : nil), let wish = plain(target, isLed: true) { return wish }
        }
        return amount(words)
    }

    private func plain(_ target: Target, isLed: Bool = false) -> Wish? {
        switch target {
        case .command(let command):
            guard CommandName.of(command)?.isSwitch == true, let isOn = isOn(command) else { return .command(command) }
            return .turn(command, isLed || !isOn)
        case .off(let command): return .turn(command, false)
        case .entry(let name, let isOn, let percent):
            // Without a number it says nothing yet.
            if percent != nil { return nil }
            return isOn.map { .turnEntry(name, isLed || !$0) } ?? .entry(name)
        case .value(let setting, let value): return value.map { .value(setting, $0) } ?? .choose(setting)
        }
    }

    /// "overlay opacity 50%", "set night brightness to 30 percent"
    private func amount(_ all: [String]) -> Wish? {
        var words = all.filter { !["percent", "%", "to", "at", "set", "make", "change"].contains($0) }
        guard words.count > 1, let place = words.lastIndex(where: { Double($0.replacingOccurrences(of: "%", with: "")) != nil }), let number = Double(words[place].replacingOccurrences(of: "%", with: "")) else { return nil }
        words.remove(at: place)
        let key = words.joined(separator: " "), found = (phrases[key] ?? []) + (names[key] ?? [])
        for case .entry(let name, _, let range?) in found { return .amount(name, min(max(number, range.lowerBound), range.upperBound)) }
        return nil
    }

    /// Whether this is the bare name of something with a state, so that a word before the name next to it counts for it, too.
    func isSwitch(_ text: String) -> Bool {
        let key = Self.key(text)
        return ((phrases[key] ?? []) + (names[key] ?? [])).contains { target in
            switch target {
            case .command(let command): CommandName.of(command)?.isSwitch == true
            case .entry(_, let isOn, _): isOn != nil
            case .value, .off: false
            }
        }
    }
}
