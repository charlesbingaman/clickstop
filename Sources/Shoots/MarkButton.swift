import Foundation
import Words

/// One of the buttons over a photo, as the user has set it up.
public struct MarkButton: Equatable, Sendable {
    /// What a press does, in order. If all of it is there already, a press takes it away again.
    public var actions: [MarkAction]
    /// What holding the button does instead. Empty for nothing more.
    public var hold: [MarkAction]
    /// Empty for a name made from what the button does.
    public var label: String
    /// The name of an SF Symbol. Nil shows what the button does.
    public var symbol: String?
    /// The color of the button once its marks are on. Nil follows the color label.
    public var tint: PhotoMarks.Color?
    public var key: String

    public init(_ actions: MarkAction..., hold: [MarkAction] = [], label: String = "", symbol: String? = nil,
                tint: PhotoMarks.Color? = nil, key: String = "") {
        (self.actions, self.hold, self.label, self.symbol, self.tint, self.key) = (actions, hold, label, symbol, tint, key)
    }

    /// Whether the photo has everything this button gives.
    public func isOn(_ marks: PhotoMarks) -> Bool {
        let given = actions.filter(\.gives)
        if given.isEmpty {
            return actions.contains(.stepFlag) && marks.flag != nil || actions.contains(.stepStars) && marks.stars > 0
                || actions.contains(.stepColor) && marks.color != nil
        }
        return given.allSatisfy { action in
            switch action {
            case .flag(let flag): return marks.flag == flag
            case .stars(let stars): return marks.stars == stars
            case .color(let color): return marks.color == color
            default: return true
            }
        }
    }

    /// The color to show the button in when it is on.
    public func shade(for marks: PhotoMarks) -> PhotoMarks.Color? {
        if let tint { return tint }
        if actions.contains(.stepColor) { return marks.color }
        return actions.lazy.compactMap { if case .color(let color) = $0 { return color } else { return nil } }.first
    }

    /// The new marks, and what else is to be done after them. A press that takes marks away does nothing more,
    /// so that a slip can be put right without the photo leaving the screen.
    public static func run(_ actions: [MarkAction], on marks: PhotoMarks, takesAway: Bool = false) -> (marks: PhotoMarks, then: [MarkAction]) {
        var new = marks
        for action in actions {
            switch action {
            case .flag(let flag): new.flag = takesAway ? nil : flag
            case .stars(let stars): new.stars = takesAway ? 0 : stars
            case .color(let color): new.color = takesAway ? nil : color
            case .stepFlag: new.flag = marks.flag == nil ? .pick : marks.flag == .pick ? .reject : nil
            case .stepStars: new.stars = marks.stars >= 5 ? 0 : marks.stars + 1
            case .stepColor:
                let all = PhotoMarks.Color.allCases
                let next = marks.color.flatMap { all.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                new.color = all.indices.contains(next) ? all[next] : nil
            case .clear: new = PhotoMarks()
            default: break
            }
        }
        return (new, takesAway ? [] : actions.filter { !$0.marks })
    }

    public func press(on marks: PhotoMarks) -> (marks: PhotoMarks, then: [MarkAction]) {
        Self.run(actions, on: marks, takesAway: takesAway(from: marks))
    }

    /// Giving what a photo has already takes it away.
    public func takesAway(from marks: PhotoMarks) -> Bool { actions.contains(where: \.gives) && isOn(marks) }

    /// The user's name for the button, or one that says what it does to this photo.
    public func title(for marks: PhotoMarks = PhotoMarks()) -> String {
        if !label.isEmpty { return label }
        var parts = actions.filter { !$0.moves }.map { action -> String in
            switch action {
            case .stepFlag: return marks.flag.map { MarkAction.flag($0).title } ?? action.title
            case .stepStars: return marks.stars > 0 ? MarkAction.stars(marks.stars).title : loc("Stars")
            case .stepColor: return marks.color.map { MarkAction.color($0).title } ?? loc("Color")
            default: return action.title
            }
        }
        // Where it goes next matters only if it does nothing else.
        if parts.isEmpty { parts = actions.map(\.title) }
        guard let first = parts.first else { return loc("Does nothing") }
        return ([first] + parts.dropFirst().map { $0 == loc("Send to Lightroom") ? loc("send to Lightroom") : $0.inSentence }).joined(separator: ", ")
    }
}

extension MarkButton: Codable {
    private enum CodingKeys: String, CodingKey {
        case actions, hold, label, symbol, tint, key
        // From the app's first version, where a button did one kind of thing.
        case kind, flag, stars, color, movesOn
    }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init(label: try saved.decodeIfPresent(String.self, forKey: .label) ?? "",
                  symbol: try saved.decodeIfPresent(String.self, forKey: .symbol),
                  tint: (try? saved.decodeIfPresent(PhotoMarks.Color.self, forKey: .tint)) ?? nil,
                  key: try saved.decodeIfPresent(String.self, forKey: .key) ?? "")
        func words(_ key: CodingKeys) throws -> [MarkAction]? {
            // An action from a newer version is left out, and the rest still works.
            try saved.decodeIfPresent([String].self, forKey: key)?.compactMap(MarkAction.init(word:))
        }
        hold = try words(.hold) ?? []
        if let actions = try words(.actions) {
            self.actions = actions
            return
        }
        switch try saved.decodeIfPresent(String.self, forKey: .kind) {
        case "Step through pick and reject": actions = [.stepFlag]
        case "Step through stars": actions = [.stepStars]
        case "Step through colors": actions = [.stepColor]
        case "Clear marks": actions = [.clear]
        case "Next photo": actions = [.next]
        case "Previous photo": actions = [.previous]
        default:
            if let flag = try saved.decodeIfPresent(PhotoMarks.Flag.self, forKey: .flag) { actions.append(.flag(flag)) }
            if let stars = try saved.decodeIfPresent(Int.self, forKey: .stars) { actions.append(.stars(stars)) }
            if let color = try saved.decodeIfPresent(PhotoMarks.Color.self, forKey: .color) { actions.append(.color(color)) }
        }
        if try saved.decodeIfPresent(Bool.self, forKey: .movesOn) == true, !actions.contains(where: \.moves) { actions.append(.next) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(actions, forKey: .actions)
        if !hold.isEmpty { try container.encode(hold, forKey: .hold) }
        if !label.isEmpty { try container.encode(label, forKey: .label) }
        try container.encodeIfPresent(symbol, forKey: .symbol)
        try container.encodeIfPresent(tint, forKey: .tint)
        try container.encode(key, forKey: .key)
    }
}
