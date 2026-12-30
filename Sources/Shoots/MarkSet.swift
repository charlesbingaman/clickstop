import Foundation
import Words

/// How the photo is divided into zones. Each zone is one large button.
public enum ZoneLayout: String, Codable, CaseIterable, Sendable {
    case halves = "Two Halves", feature = "One Large, Two Small", quarters = "Quarters", sixths = "Six", strip = "Bottom Strip"

    public var count: Int {
        switch self {
        case .halves: return 2
        case .feature: return 3
        case .quarters, .strip: return 4
        case .sixths: return 6
        }
    }

    /// Which way the zones can be made larger or smaller.
    public var splitsAcross: Bool { self != .strip }
    public var splitsDown: Bool { self != .halves }

    /// Where zones of the same size meet. At the bottom of a photo, a quarter of its height is enough.
    public var evenSplit: (x: Double, y: Double) { (self == .sixths ? 1.0 / 3 : 0.5, self == .strip ? 0.75 : 0.5) }

    public enum Side: Sendable { case left, middle, right }

    /// A zone in parts of the picture, from 0 to 1, and where its label sits: at the outer edge, away from faces.
    public struct Zone: Equatable, Sendable {
        public let x, y, width, height: Double
        public let side: Side
        public let isTop: Bool
    }

    public static let range = 0.2...0.8

    /// - Parameters:
    ///   - x: where the zones meet from left to right. For six zones, the width of the middle column.
    ///   - y: where they meet from top to bottom.
    public func zones(x: Double = 0.5, y: Double = 0.5) -> [Zone] {
        let x = min(max(x, Self.range.lowerBound), Self.range.upperBound), y = min(max(y, Self.range.lowerBound), Self.range.upperBound)
        func zone(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double) -> Zone {
            Zone(x: left, y: top, width: right - left, height: bottom - top,
                 side: left == 0 ? .left : right == 1 ? .right : .middle, isTop: top == 0 && bottom < 1)
        }
        switch self {
        case .halves: return [zone(0, 0, x, 1), zone(x, 0, 1, 1)]
        case .feature: return [zone(0, 0, x, 1), zone(x, 0, 1, y), zone(x, y, 1, 1)]
        case .quarters: return [zone(0, 0, x, y), zone(x, 0, 1, y), zone(0, y, x, 1), zone(x, y, 1, 1)]
        case .sixths:
            let side = (1 - min(x, 0.6)) / 2
            let columns = [(0, side), (side, 1 - side), (1 - side, 1)]
            return columns.map { zone($0.0, 0, $0.1, y) } + columns.map { zone($0.0, y, $0.1, 1) }
        case .strip:
            return (0..<4).map { zone(Double($0) / 4, max(y, 0.5), Double($0 + 1) / 4, 1) }
        }
    }
}

/// How the buttons on the photo look.
public struct MarkLook: Codable, Equatable, Sendable {
    public enum Showing: String, Codable, CaseIterable, Sendable {
        case always = "Always", pointing = "When Pointing at It", held = "While the Key Is Held"
    }
    public enum Labels: String, Codable, CaseIterable, Sendable {
        case full = "Name and Key", name = "Name", symbol = "Icon"
    }
    public enum Size: String, Codable, CaseIterable, Sendable {
        case compact = "Small", regular = "Medium", large = "Large"
    }

    public var showing = Showing.always
    public var labels = Labels.full
    public var size = Size.regular
    /// Where the button and its zones appear.
    public enum Place: String, Codable, CaseIterable, Sendable { case shooting = "Shooting", culling = "Culling" }
    public var places = Set(Place.allCases)
    /// How visible the lines around the zones are, from 0 to 1.
    public var outline = 0.3
    /// A light tap on the trackpad with each mark, where there is one.
    public var taps = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        showing = (try? saved.decodeIfPresent(Showing.self, forKey: .showing)) ?? showing
        labels = (try? saved.decodeIfPresent(Labels.self, forKey: .labels)) ?? labels
        size = (try? saved.decodeIfPresent(Size.self, forKey: .size)) ?? size
        places = (try? saved.decodeIfPresent(Set<Place>.self, forKey: .places)) ?? places
        outline = min(max((try? saved.decodeIfPresent(Double.self, forKey: .outline)) ?? outline, 0), 1)
        taps = (try? saved.decodeIfPresent(Bool.self, forKey: .taps)) ?? taps
    }
}

/// A button beside the filmstrip, and the buttons it puts on the photo that is chosen there.
public struct MarkSet: Equatable, Sendable {
    public var name: String
    /// The name of an SF Symbol.
    public var symbol: String
    public var key: String
    public var layout: ZoneLayout
    /// Where the zones meet.
    public var splitX: Double
    public var splitY: Double
    public var look: MarkLook
    /// Every button that was ever set up. The layout decides how many of them show, so a smaller one forgets nothing.
    public private(set) var stored: [MarkButton]

    public init(name: String, symbol: String, key: String, layout: ZoneLayout = .quarters, splitX: Double = 0.5, splitY: Double = 0.5,
                look: MarkLook = MarkLook(), buttons: [MarkButton]) {
        (self.name, self.symbol, self.key, self.layout, self.splitX, self.splitY, self.look) = (name, symbol, key, layout, splitX, splitY, look)
        stored = Self.filled(buttons)
    }

    public var buttons: [MarkButton] {
        get { Array(stored.prefix(layout.count)) }
        set { stored = Self.filled(newValue + stored.dropFirst(newValue.count)) }
    }

    public var zones: [ZoneLayout.Zone] { layout.zones(x: splitX, y: splitY) }

    private static func filled(_ buttons: [MarkButton]) -> [MarkButton] {
        let most = ZoneLayout.allCases.map(\.count).max()!
        return (buttons + (buttons.count..<max(most, buttons.count)).map { MarkButton(key: "\($0 + 1)") }).prefix(most).map { $0 }
    }

    /// Two buttons may not listen to the same key.
    public func repeatsKey(of index: Int) -> Bool {
        buttons.indices.contains { $0 != index && buttons[$0].key == buttons[index].key }
    }

    public mutating func swap(_ a: Int, _ b: Int) {
        guard stored.indices.contains(a), stored.indices.contains(b) else { return }
        stored.swapAt(a, b)
        // The keys stay in their places, so that 1 is always at the top left.
        (stored[a].key, stored[b].key) = (stored[b].key, stored[a].key)
    }

    /// What to call the step from an older version to this one, and whether more of the same belongs to it,
    /// as while typing or dragging.
    public func change(from old: MarkSet) -> (name: String, goesOn: Bool) {
        if layout != old.layout { return (loc("Change Layout"), false) }
        if splitX != old.splitX || splitY != old.splitY { return (loc("Resize Zones"), true) }
        if name != old.name { return (loc("Rename Button"), true) }
        if symbol != old.symbol { return (loc("Change Icon"), false) }
        if key != old.key { return (loc("Change Key"), false) }
        if look.outline != old.look.outline { return (loc("Change Outline"), true) }
        if look != old.look { return (loc("Change Look"), false) }
        let changed = stored.indices.filter { stored[$0] != old.stored[$0] }
        guard changed.count < 2 else { return (loc("Swap Zones"), false) }
        guard let index = changed.first else { return (loc("Change Marking Button"), false) }
        let (new, old) = (stored[index], old.stored[index])
        if new.label != old.label { return (loc("Rename Zone"), true) }
        if new.symbol != old.symbol { return (loc("Change Icon"), false) }
        if new.tint != old.tint { return (loc("Change Color"), false) }
        if new.key != old.key { return (loc("Change Key"), false) }
        let (now, before) = (new.actions.count + new.hold.count, old.actions.count + old.hold.count)
        return (now > before ? loc("Add Action") : now < before ? loc("Remove Action") : loc("Change Actions"), false)
    }

    // MARK: Ready-made

    public static let standard = [rate, colors]

    /// Sets to start from.
    public static let library = [rate, colors, fast, client, bursts, stars]
    public static let most = 6

    private static let rate = MarkSet(name: loc("Rate"), symbol: "star", key: "R", buttons: [
        MarkButton(.stepFlag, hold: [.clear], key: "1"), MarkButton(.stars(3), key: "2"),
        MarkButton(.stars(4), key: "3"), MarkButton(.stars(5), key: "4"),
    ])
    private static let colors = MarkSet(name: loc("Label"), symbol: "tag", key: "B", buttons: [
        MarkButton(.color(.red), key: "1"), MarkButton(.color(.yellow), key: "2"),
        MarkButton(.color(.green), key: "3"), MarkButton(.color(.blue), key: "4"),
    ])
    private static let fast = MarkSet(name: loc("Fast Cull"), symbol: "bolt", key: "R", layout: .halves, buttons: [
        MarkButton(.flag(.reject), .next, tint: .red, key: "1"), MarkButton(.flag(.pick), .next, hold: [.flag(.pick), .stars(5), .next], tint: .green, key: "2"),
    ])
    private static let client = MarkSet(name: loc("Client"), symbol: "person.2", key: "R", layout: .feature, buttons: [
        MarkButton(.flag(.pick), .stars(5), .color(.green), .next, label: loc("Yes"), key: "1"),
        MarkButton(.stars(3), .color(.yellow), .next, label: loc("Maybe"), key: "2"),
        MarkButton(.flag(.reject), .color(.red), .next, label: loc("No"), key: "3"),
    ])
    private static let bursts = MarkSet(name: loc("Bursts"), symbol: "square.stack.3d.down.right", key: "R", buttons: [
        MarkButton(.keepOnly, .nextGroup, label: loc("Keep This One"), tint: .green, key: "1"), MarkButton(.flag(.pick), .next, tint: .green, key: "2"),
        MarkButton(.previousGroup, key: "3"), MarkButton(.nextGroup, key: "4"),
    ])
    private static let stars = MarkSet(name: loc("Stars"), symbol: "star.leadinghalf.filled", key: "R", layout: .sixths, splitX: 1.0 / 3, buttons:
        (1...5).map { MarkButton(.stars($0), .next, key: "\($0)") } + [MarkButton(.flag(.reject), .next, tint: .red, key: "6")])
}

extension MarkSet: Codable {
    private enum CodingKeys: String, CodingKey { case name, symbol, key, layout, splitX, splitY, look, buttons }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        // Outside of these the handle that moves it would be out of reach.
        func split(_ key: CodingKeys) throws -> Double {
            min(max(try saved.decodeIfPresent(Double.self, forKey: key) ?? 0.5, ZoneLayout.range.lowerBound), ZoneLayout.range.upperBound)
        }
        self.init(name: try saved.decode(String.self, forKey: .name), symbol: try saved.decode(String.self, forKey: .symbol),
                  key: try saved.decode(String.self, forKey: .key),
                  layout: (try? saved.decodeIfPresent(ZoneLayout.self, forKey: .layout)) ?? .quarters,
                  splitX: try split(.splitX),
                  splitY: try split(.splitY),
                  look: try saved.decodeIfPresent(MarkLook.self, forKey: .look) ?? MarkLook(),
                  buttons: try saved.decode([MarkButton].self, forKey: .buttons))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(key, forKey: .key)
        try container.encode(layout, forKey: .layout)
        try container.encode(splitX, forKey: .splitX)
        try container.encode(splitY, forKey: .splitY)
        try container.encode(look, forKey: .look)
        try container.encode(stored, forKey: .buttons)
    }
}
