import Foundation
import Words
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A picture shape, such as 4:5.
public struct FrameRatio: Codable, Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(_ width: Double, _ height: Double) {
        self.width = width
        self.height = height
    }

    /// Nil when one side is nothing.
    public var value: Double? { width > 0 && height > 0 ? width / height : nil }
    public var name: String { "\(Self.text(width)):\(Self.text(height))" }
    public var turned: FrameRatio { FrameRatio(height, width) }

    private static func text(_ side: Double) -> String { side == side.rounded() ? String(Int(side)) : String(side) }

    public static let usual: [FrameRatio] = [
        .init(1, 1), .init(4, 5), .init(5, 7), .init(2, 3), .init(3, 4), .init(9, 16),
        .init(5, 4), .init(7, 5), .init(4, 3), .init(16, 9), .init(1.91, 1), .init(2.39, 1),
    ]

    /// The largest frame of this shape in the middle of a picture.
    public func frame(in size: CGSize) -> CGRect {
        guard let value else { return CGRect(origin: .zero, size: size) }
        let width = min(size.width, size.height * value), height = width / value
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }
}

/// One drawing over the live view, with a look of its own. Several can be on at once.
public struct Overlay: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case thirds = "Thirds", golden = "Golden Ratio", spiral = "Golden Spiral", triangles = "Golden Triangles"
        case diagonals = "Diagonals", center = "Center", grid = "Grid"
        case safeArea = "Safe Area", frame = "Frame", lines = "Your Own Lines"
    }

    public private(set) var id = UUID()
    public var kind: Kind
    public var isOn = true
    /// For a grid.
    public var columns = 6
    public var rows = 4
    /// Between the safe area and each edge, in percent.
    public var inset = 10.0
    public var ratio = FrameRatio(4, 5)
    /// Which corner a spiral or the triangles start from.
    public var flipsAcross = false
    public var flipsDown = false
    public var lines: [GuideLine] = []

    /// Red, green and blue in one number, as in 0xFFFFFF.
    public var color = 0xFFFFFF
    public var opacity = 0.7
    public var width = 1.0
    public var isDashed = false

    public init(_ kind: Kind) { self.kind = kind }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ standard: Value) -> Value {
            (try? saved.decodeIfPresent(Value.self, forKey: key)) ?? standard
        }
        kind = try saved.decode(Kind.self, forKey: .kind)
        id = read(.id, id)
        isOn = read(.isOn, isOn)
        columns = min(max(read(.columns, columns), 1), 40)
        rows = min(max(read(.rows, rows), 1), 40)
        inset = read(.inset, inset)
        ratio = read(.ratio, ratio)
        flipsAcross = read(.flipsAcross, flipsAcross)
        flipsDown = read(.flipsDown, flipsDown)
        lines = read(.lines, lines)
        color = read(.color, color)
        opacity = read(.opacity, opacity)
        width = read(.width, width)
        isDashed = read(.isDashed, isDashed)
    }

    /// With an identity of its own, for a copied set.
    public func copy() -> Overlay {
        var copy = self
        copy.id = UUID()
        return copy
    }

    /// The name with what sets it apart.
    public var title: String {
        switch kind {
        case .grid: "Grid \(columns) × \(rows)"
        case .safeArea: loc("Safe Area \(Int(inset.rounded()))%")
        case .frame: loc("Frame \(ratio.name)")
        default: kind.rawValue
        }
    }

    /// What to draw, as lines through these points.
    public func strokes(in size: CGSize) -> [[CGPoint]] {
        guard size.width > 0, size.height > 0 else { return [] }
        switch kind {
        case .thirds: return cross([1.0 / 3, 2.0 / 3], [1.0 / 3, 2.0 / 3], size)
        case .golden: return cross([0.381966, 0.618034], [0.381966, 0.618034], size)
        case .center: return cross([0.5], [0.5], size)
        case .grid:
            return cross((1..<max(columns, 1)).map { Double($0) / Double(columns) }, (1..<max(rows, 1)).map { Double($0) / Double(rows) }, size)
        case .diagonals:
            return [[.zero, CGPoint(x: size.width, y: size.height)], [CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: 0)]]
        case .spiral: return flipped([Self.spiral.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }], size)
        case .triangles: return flipped(triangles(size), size)
        case .safeArea:
            let part = min(max(inset, 0), 49) / 100
            return [Self.outline(CGRect(x: size.width * part, y: size.height * part,
                                        width: size.width * (1 - 2 * part), height: size.height * (1 - 2 * part)))]
        case .frame: return [Self.outline(ratio.frame(in: size))]
        case .lines:
            return lines.map { line in
                let (start, end) = line.edges(in: size)
                return [start, end]
            }
        }
    }

    private func cross(_ across: [Double], _ down: [Double], _ size: CGSize) -> [[CGPoint]] {
        across.map { [CGPoint(x: $0 * size.width, y: 0), CGPoint(x: $0 * size.width, y: size.height)] }
            + down.map { [CGPoint(x: 0, y: $0 * size.height), CGPoint(x: size.width, y: $0 * size.height)] }
    }

    private func flipped(_ strokes: [[CGPoint]], _ size: CGSize) -> [[CGPoint]] {
        strokes.map { $0.map { CGPoint(x: flipsAcross ? size.width - $0.x : $0.x, y: flipsDown ? size.height - $0.y : $0.y) } }
    }

    private static func outline(_ area: CGRect) -> [CGPoint] {
        [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY),
         CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.minX, y: area.minY)]
    }

    /// One diagonal, and a line from each other corner that meets it at a right angle.
    private func triangles(_ size: CGSize) -> [[CGPoint]] {
        let w = size.width, h = size.height
        // Along the diagonal from the bottom left, where the line from the top left meets it.
        let part = h * h / (w * w + h * h)
        return [[CGPoint(x: 0, y: h), CGPoint(x: w, y: 0)],
                [.zero, CGPoint(x: w * part, y: h - h * part)],
                [CGPoint(x: w, y: h), CGPoint(x: w * (1 - part), y: h * part)]]
    }

    /// Quarter circles in smaller and smaller squares, stretched to fill the picture as photographers know it.
    private static let spiral: [CGPoint] = {
        let phi = (1 + 5.0.squareRoot()) / 2
        var area = CGRect(x: 0, y: 0, width: phi, height: 1)
        var points: [CGPoint] = []
        for turn in 0..<10 {
            let side = min(area.width, area.height)
            let center: CGPoint, from: CGPoint, to: CGPoint, rest: CGRect
            switch turn % 4 {
            case 0: // the square on the left
                center = CGPoint(x: area.minX + side, y: area.maxY)
                (from, to) = (CGPoint(x: -1, y: 0), CGPoint(x: 0, y: -1))
                rest = CGRect(x: area.minX + side, y: area.minY, width: area.width - side, height: area.height)
            case 1: // on top
                center = CGPoint(x: area.minX, y: area.minY + side)
                (from, to) = (CGPoint(x: 0, y: -1), CGPoint(x: 1, y: 0))
                rest = CGRect(x: area.minX, y: area.minY + side, width: area.width, height: area.height - side)
            case 2: // on the right
                center = CGPoint(x: area.maxX - side, y: area.minY)
                (from, to) = (CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1))
                rest = CGRect(x: area.minX, y: area.minY, width: area.width - side, height: area.height)
            default: // at the bottom
                center = CGPoint(x: area.maxX, y: area.maxY - side)
                (from, to) = (CGPoint(x: 0, y: 1), CGPoint(x: -1, y: 0))
                rest = CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height - side)
            }
            for step in (points.isEmpty ? 0 : 1)...48 {
                let angle = Double(step) / 48 * .pi / 2
                points.append(CGPoint(x: (center.x + side * (cos(angle) * from.x + sin(angle) * to.x)) / phi,
                                      y: center.y + side * (cos(angle) * from.y + sin(angle) * to.y)))
            }
            area = rest
        }
        return points
    }()
}

/// Darkens what a crop would cut away. The photo itself is not cut.
public struct CropMask: Codable, Equatable, Sendable {
    /// Nil shows the whole picture.
    public var ratio: FrameRatio?
    public var darkness = 0.62
    public var hasBorder = true

    public init(ratio: FrameRatio? = nil) { self.ratio = ratio }
}

/// Overlays and a crop under one name, for one kind of work.
public struct OverlaySet: Codable, Equatable, Identifiable, Sendable {
    public private(set) var id = UUID()
    public var name: String
    public var overlays: [Overlay]
    public var crop = CropMask()

    public init(_ name: String, _ overlays: [Overlay], crop: CropMask = CropMask()) {
        self.name = name
        self.overlays = overlays
        self.crop = crop
    }

    /// The designs that show.
    public var shown: Set<Overlay.Kind> { Set(overlays.filter(\.isOn).map(\.kind)) }

    /// Shows one design alone, in the look it had before. The others are only switched off.
    /// - Parameter adds: puts it beside those that show, or takes it away again.
    public mutating func show(_ kind: Overlay.Kind, adds: Bool = false) {
        let isOn = !adds || !shown.contains(kind)
        if !overlays.contains(where: { $0.kind == kind }) { overlays.append(Overlay(kind)) }
        for index in overlays.indices {
            if overlays[index].kind == kind { overlays[index].isOn = isOn } else if !adds { overlays[index].isOn = false }
        }
    }

    /// The design after the one that shows. Lines of one's own only count if there are some.
    public mutating func showNext() {
        let all = Overlay.Kind.allCases.filter { kind in kind != .lines || overlays.contains { $0.kind == .lines && !$0.lines.isEmpty } }
        let now = all.lastIndex(where: shown.contains) ?? all.count - 1
        show(all[(now + 1) % all.count])
    }

    public func copy(named name: String) -> OverlaySet { OverlaySet(name, overlays.map { $0.copy() }, crop: crop) }

    public static var standard: [OverlaySet] {
        var story = Overlay(.frame), feed = Overlay(.frame)
        story.ratio = FrameRatio(9, 16)
        feed.color = 0xFFD60A
        return [OverlaySet(loc("Composition"), [Overlay(.thirds)]),
                OverlaySet(loc("Product"), [Overlay(.center), Overlay(.safeArea)]),
                OverlaySet(loc("Social Media"), [feed, story], crop: CropMask())]
    }
}
