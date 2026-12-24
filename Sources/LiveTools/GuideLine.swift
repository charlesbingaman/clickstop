import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A line laid over the picture to match a wall, a table or a horizon. Its two handles are
/// kept as fractions of the picture, and the line runs on through them to the edges.
public struct GuideLine: Codable, Equatable, Identifiable, Sendable {
    public private(set) var id = UUID()
    public private(set) var start: CGPoint
    public private(set) var end: CGPoint

    public enum Part: Sendable { case start, end, whole }

    public init(from start: CGPoint, to end: CGPoint) {
        self.start = start
        self.end = end
    }

    public static func vertical(at x: Double) -> GuideLine { .init(from: CGPoint(x: x, y: 0.2), to: CGPoint(x: x, y: 0.8)) }
    public static func horizontal(at y: Double) -> GuideLine { .init(from: CGPoint(x: 0.2, y: y), to: CGPoint(x: 0.8, y: y)) }

    public func copy() -> GuideLine {
        // To the side it has room for, so that the copy can be seen.
        GuideLine(from: start, to: end).moved(x: max(start.x, end.x) < 0.95 ? 0.05 : -0.05, y: 0)
    }

    // MARK: Reading

    /// Degrees from level, above -90 and up to 90. A line that rises to the right is positive.
    public func angle(in size: CGSize) -> Double {
        let degrees = atan2(-(end.y - start.y) * size.height, (end.x - start.x) * size.width) * 180 / .pi
        // The small margin keeps a vertical line from flickering between 90 and -90.
        // Adding zero turns a level line's -0 into 0.
        return (degrees > 90.0001 ? degrees - 180 : degrees <= -89.9999 ? degrees + 180 : degrees) + 0
    }

    /// Where the line meets the edges of the picture.
    public func edges(in size: CGSize) -> (CGPoint, CGPoint) {
        let dx = end.x - start.x, dy = end.y - start.y
        var low = -Double.infinity, high = Double.infinity
        for (from, by) in [(start.x, dx), (start.y, dy)] where abs(by) > 1e-9 {
            low = max(low, min(-from / by, (1 - from) / by))
            high = min(high, max(-from / by, (1 - from) / by))
        }
        guard low.isFinite, high.isFinite else { return (Self.scaled(start, size), Self.scaled(end, size)) }
        return (Self.scaled(CGPoint(x: start.x + dx * low, y: start.y + dy * low), size),
                Self.scaled(CGPoint(x: start.x + dx * high, y: start.y + dy * high), size))
    }

    /// The part of the line a finger at this place takes hold of, and how far away it is.
    public func part(near place: CGPoint, in size: CGSize) -> (part: Part, distance: Double)? {
        let a = Self.scaled(start, size), b = Self.scaled(end, size)
        let toStart = Self.distance(place, a), toEnd = Self.distance(place, b)
        if min(toStart, toEnd) <= 26 { return toStart <= toEnd ? (.start, toStart) : (.end, toEnd) }
        let length = Self.distance(a, b)
        guard length > 0 else { return nil }
        let away = abs((b.x - a.x) * (a.y - place.y) - (a.x - place.x) * (b.y - a.y)) / length
        return away <= 22 ? (.whole, away) : nil
    }

    // MARK: Changing

    /// Moves the line without turning it. It stops where a handle would leave the picture.
    public func moved(x: Double, y: Double) -> GuideLine {
        var line = self
        let dx = min(max(x, -min(start.x, end.x)), 1 - max(start.x, end.x))
        let dy = min(max(y, -min(start.y, end.y)), 1 - max(start.y, end.y))
        line.start = CGPoint(x: start.x + dx, y: start.y + dy)
        line.end = CGPoint(x: end.x + dx, y: end.y + dy)
        return line
    }

    /// Moves one handle while the other stays pinned. It holds on to exactly level and upright.
    public func dragged(_ part: Part, x: Double, y: Double, in size: CGSize) -> GuideLine {
        guard part != .whole else { return moved(x: x, y: y) }
        let pinned = part == .start ? end : start, held = part == .start ? start : end
        var place = CGPoint(x: min(max(held.x + x, 0), 1), y: min(max(held.y + y, 0), 1))
        let across = abs(place.x - pinned.x) * size.width, down = abs(place.y - pinned.y) * size.height
        // Handles on top of each other would leave the line without a direction.
        guard hypot(across, down) >= 40 else { return self }
        let snap = tan(0.6 * .pi / 180)
        if across < down * snap { place.x = pinned.x } else if down < across * snap { place.y = pinned.y }
        var line = self
        if part == .start { line.start = place } else { line.end = place }
        return line
    }

    /// Turns the line around its middle.
    public func turned(by degrees: Double, in size: CGSize) -> GuideLine {
        guard size.width > 0, size.height > 0 else { return self }
        let middle = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let x = (end.x - start.x) * size.width / 2, y = (end.y - start.y) * size.height / 2
        let turn = -degrees * .pi / 180
        let half = CGPoint(x: (x * cos(turn) - y * sin(turn)) / size.width, y: (x * sin(turn) + y * cos(turn)) / size.height)
        // Shorter if a handle would leave the picture.
        var fit = 1.0
        if abs(half.x) > 0 { fit = min(fit, min(middle.x, 1 - middle.x) / abs(half.x)) }
        if abs(half.y) > 0 { fit = min(fit, min(middle.y, 1 - middle.y) / abs(half.y)) }
        fit = max(fit, 0.1)
        var line = self
        line.start = CGPoint(x: middle.x - half.x * fit, y: middle.y - half.y * fit)
        line.end = CGPoint(x: middle.x + half.x * fit, y: middle.y + half.y * fit)
        return line
    }

    private static func scaled(_ point: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: point.x * size.width, y: point.y * size.height)
    }
    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
}
