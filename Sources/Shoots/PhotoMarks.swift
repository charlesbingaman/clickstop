import Foundation

/// The user's judgement of a photo. It never touches the photo's files.
public struct PhotoMarks: Codable, Equatable, Sendable {
    public enum Flag: String, Codable, Sendable { case pick, reject }
    public enum Color: String, Codable, CaseIterable, Sendable { case red, yellow, green, blue, purple }

    public var flag: Flag?
    public var stars = 0
    public var color: Color?

    public init(flag: Flag? = nil, stars: Int = 0, color: Color? = nil) {
        self.flag = flag
        self.stars = stars
        self.color = color
    }

    public var isEmpty: Bool { self == PhotoMarks() }
}

/// One of the four buttons over a photo, as the user has set it up.
public struct MarkButton: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Gives any mix of flag, stars and color at once. A second press takes them away.
        case marks = "Give marks"
        case stepFlag = "Step through pick and reject"
        case stepStars = "Step through stars"
        case stepColor = "Step through colors"
        case clear = "Clear marks"
        case next = "Next photo"
        case previous = "Previous photo"
    }

    public var kind: Kind
    /// Nil leaves the photo's own flag, stars or color as they are.
    public var flag: PhotoMarks.Flag?
    public var stars: Int?
    public var color: PhotoMarks.Color?
    /// Empty for a name made from what the button does.
    public var label = ""
    /// The color of the button once its marks are on. Nil follows the color label.
    public var tint: PhotoMarks.Color?
    public var key: String
    public var movesOn: Bool

    public init(_ kind: Kind = .marks, flag: PhotoMarks.Flag? = nil, stars: Int? = nil, color: PhotoMarks.Color? = nil,
                label: String = "", tint: PhotoMarks.Color? = nil, key: String, movesOn: Bool = false) {
        self.kind = kind
        self.flag = flag
        self.stars = stars
        self.color = color
        self.label = label
        self.tint = tint
        self.key = key
        self.movesOn = movesOn
    }

    /// Whether the photo has everything this button gives.
    public func isOn(_ marks: PhotoMarks) -> Bool {
        switch kind {
        case .marks:
            guard flag != nil || stars != nil || color != nil else { return false }
            return (flag == nil || marks.flag == flag) && (stars == nil || marks.stars == stars)
                && (color == nil || marks.color == color)
        case .stepFlag: return marks.flag != nil
        case .stepStars: return marks.stars > 0
        case .stepColor: return marks.color != nil
        case .clear, .next, .previous: return false
        }
    }

    public func apply(to marks: PhotoMarks) -> PhotoMarks {
        var new = marks
        switch kind {
        case .marks:
            let undo = isOn(marks)
            if let flag { new.flag = undo ? nil : flag }
            if let stars { new.stars = undo ? 0 : stars }
            if let color { new.color = undo ? nil : color }
        case .stepFlag: new.flag = marks.flag == nil ? .pick : marks.flag == .pick ? .reject : nil
        case .stepStars: new.stars = marks.stars >= 5 ? 0 : marks.stars + 1
        case .stepColor:
            let all = PhotoMarks.Color.allCases
            let next = marks.color.flatMap { all.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            new.color = all.indices.contains(next) ? all[next] : nil
        case .clear: new = PhotoMarks()
        case .next, .previous: break
        }
        return new
    }

    /// The user's name for the button, or one that says what it does to this photo.
    public func title(for marks: PhotoMarks = PhotoMarks()) -> String {
        if !label.isEmpty { return label }
        func count(_ stars: Int) -> String { stars == 0 ? "No stars" : stars == 1 ? "1 star" : "\(stars) stars" }
        func name(_ flag: PhotoMarks.Flag) -> String { flag == .pick ? "Pick" : "Reject" }
        switch kind {
        case .marks:
            let parts = [flag.map(name), stars.map(count), color.map(\.rawValue)].compactMap { $0 }
            guard let first = parts.first else { return "No marks chosen" }
            return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst().map { $0.lowercased() })
                .joined(separator: ", ")
        case .stepFlag: return marks.flag.map(name) ?? "Pick or reject"
        case .stepStars: return marks.stars > 0 ? count(marks.stars) : "Stars"
        case .stepColor: return marks.color?.rawValue.capitalized ?? "Color"
        case .clear, .next, .previous: return kind.rawValue
        }
    }
}

/// A button beside the filmstrip, and the four buttons it puts over the photo.
public struct MarkSet: Codable, Equatable, Sendable {
    public var name: String
    /// The name of an SF Symbol.
    public var symbol: String
    public var key: String
    public var buttons: [MarkButton]

    public init(name: String, symbol: String, key: String, buttons: [MarkButton]) {
        self.name = name
        self.symbol = symbol
        self.key = key
        self.buttons = buttons
    }

    /// Two buttons may not listen to the same key.
    public func repeatsKey(of index: Int) -> Bool {
        buttons.indices.contains { $0 != index && buttons[$0].key == buttons[index].key }
    }

    public static let standard = [rate, colors]

    /// Sets to start from.
    public static let library = [rate, colors, fast, client, stars]

    private static let rate = MarkSet(name: "Rate", symbol: "star", key: "R", buttons: [
        MarkButton(.stepFlag, key: "1"), MarkButton(stars: 3, key: "2"),
        MarkButton(stars: 4, key: "3"), MarkButton(stars: 5, key: "4"),
    ])
    private static let colors = MarkSet(name: "Label", symbol: "tag", key: "B", buttons: [
        MarkButton(color: .red, key: "1"), MarkButton(color: .yellow, key: "2"),
        MarkButton(color: .green, key: "3"), MarkButton(color: .blue, key: "4"),
    ])
    private static let fast = MarkSet(name: "Fast cull", symbol: "bolt", key: "R", buttons: [
        MarkButton(flag: .pick, tint: .green, key: "1", movesOn: true), MarkButton(flag: .reject, tint: .red, key: "2", movesOn: true),
        MarkButton(.previous, key: "3"), MarkButton(.next, key: "4"),
    ])
    private static let client = MarkSet(name: "Client", symbol: "person.2", key: "R", buttons: [
        MarkButton(flag: .pick, stars: 5, color: .green, label: "Yes", key: "1", movesOn: true),
        MarkButton(stars: 3, color: .yellow, label: "Maybe", key: "2", movesOn: true),
        MarkButton(flag: .reject, color: .red, label: "No", key: "3", movesOn: true),
        MarkButton(.clear, key: "4"),
    ])
    private static let stars = MarkSet(name: "Stars", symbol: "star.leadinghalf.filled", key: "R", buttons: [
        MarkButton(stars: 1, key: "1"), MarkButton(stars: 2, key: "2"), MarkButton(stars: 3, key: "3"), MarkButton(stars: 4, key: "4"),
    ])
}

