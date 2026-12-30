import Foundation
import Words

/// One thing that a marking button does. A button runs a list of them in order.
public enum MarkAction: Equatable, Hashable, Sendable {
    /// Nil takes the flag, stars or color away.
    case flag(PhotoMarks.Flag?), stars(Int), color(PhotoMarks.Color?)
    case stepFlag, stepStars, stepColor, clear
    /// Picks this photo and rejects the rest of its group.
    case keepOnly
    case zoom, compare, lightroom, finder
    case next, previous, nextUnrated, nextGroup, previousGroup

    /// Whether it only gives marks, so that a second press can take them away again.
    var gives: Bool {
        switch self {
        case .flag(let flag): return flag != nil
        case .stars(let stars): return stars > 0
        case .color(let color): return color != nil
        default: return false
        }
    }

    /// Whether it changes the marks of the photo itself.
    public var marks: Bool {
        switch self {
        case .flag, .stars, .color, .stepFlag, .stepStars, .stepColor, .clear: return true
        default: return false
        }
    }

    public var moves: Bool { [.next, .previous, .nextUnrated, .nextGroup, .previousGroup].contains(self) }

    public var title: String {
        switch self {
        case .flag(let flag): return flag == .pick ? loc("Pick") : flag == .reject ? loc("Reject") : loc("No flag")
        case .stars(let stars): return stars == 0 ? loc("No stars") : stars == 1 ? loc("1 star") : loc("\(stars) stars")
        case .color(let color): return color.map { loc(key: $0.rawValue.capitalized) } ?? loc("No color")
        case .stepFlag: return loc("Pick or reject")
        case .stepStars: return loc("One more star")
        case .stepColor: return loc("Next color")
        case .clear: return loc("Clear marks")
        case .keepOnly: return loc("Keep this, reject others")
        case .zoom: return loc("Zoom")
        case .compare: return loc("Compare")
        case .lightroom: return loc("Send to Lightroom")
        case .finder: return loc("Show in Finder")
        case .next: return loc("Next photo")
        case .previous: return loc("Previous photo")
        case .nextUnrated: return loc("Next unrated photo")
        case .nextGroup: return loc("Next group")
        case .previousGroup: return loc("Previous group")
        }
    }

    public var symbol: String {
        switch self {
        case .flag(let flag): return flag == .pick ? "flag.fill" : flag == .reject ? "xmark" : "flag.slash"
        case .stars(let stars): return stars > 0 ? "star.fill" : "star.slash"
        case .color(let color): return color == nil ? "circle.slash" : "circle.fill"
        case .stepFlag: return "flag"
        case .stepStars: return "star"
        case .stepColor: return "circle.dashed"
        case .clear: return "eraser"
        case .keepOnly: return "checkmark.rectangle.stack"
        case .zoom: return "plus.magnifyingglass"
        case .compare: return "rectangle.split.2x1"
        case .lightroom: return "photo.stack"
        case .finder: return "folder"
        case .next: return "arrow.right"
        case .previous: return "arrow.left"
        case .nextUnrated: return "arrow.right.to.line"
        case .nextGroup: return "arrow.down"
        case .previousGroup: return "arrow.up"
        }
    }

    /// The choices for a new action, in the groups they are offered in.
    public static let choices: [(title: String, actions: [MarkAction])] = [
        (loc("Marks"), [.flag(.pick), .flag(.reject), .flag(nil)] + (0...5).map(MarkAction.stars)
            + PhotoMarks.Color.allCases.map { .color($0) } + [.color(nil)]),
        (loc("Step by Step"), [.stepFlag, .stepStars, .stepColor, .clear]),
        (loc("Group"), [.keepOnly, .compare]),
        (loc("Photo"), [.zoom, .lightroom, .finder]),
        (loc("Then Go To"), [.next, .previous, .nextUnrated, .nextGroup, .previousGroup]),
    ]
}

/// Saved as a word, such as "stars:3", so that an exported set can be read by people.
extension MarkAction: Codable {
    private static let plain: [String: MarkAction] = [
        "step flag": .stepFlag, "step stars": .stepStars, "step color": .stepColor, "clear": .clear, "keep only": .keepOnly,
        "zoom": .zoom, "compare": .compare, "lightroom": .lightroom, "finder": .finder, "next": .next, "previous": .previous,
        "next unrated": .nextUnrated, "next group": .nextGroup, "previous group": .previousGroup,
    ]

    public var word: String {
        switch self {
        case .flag(let flag): return "flag:\(flag?.rawValue ?? "none")"
        case .stars(let stars): return "stars:\(stars)"
        case .color(let color): return "color:\(color?.rawValue ?? "none")"
        default: return Self.plain.first { $0.value == self }!.key
        }
    }

    public init?(word: String) {
        let parts = word.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else {
            guard let action = Self.plain[word] else { return nil }
            self = action
            return
        }
        switch parts[0] {
        case "flag":
            guard parts[1] == "none" || PhotoMarks.Flag(rawValue: parts[1]) != nil else { return nil }
            self = .flag(PhotoMarks.Flag(rawValue: parts[1]))
        case "stars":
            guard let stars = Int(parts[1]), (0...5).contains(stars) else { return nil }
            self = .stars(stars)
        case "color":
            guard parts[1] == "none" || PhotoMarks.Color(rawValue: parts[1]) != nil else { return nil }
            self = .color(PhotoMarks.Color(rawValue: parts[1]))
        default: return nil
        }
    }

    public init(from decoder: Decoder) throws {
        let word = try decoder.singleValueContainer().decode(String.self)
        guard let action = MarkAction(word: word) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown action \(word)"))
        }
        self = action
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(word)
    }
}
