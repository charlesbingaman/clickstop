import Foundation

/// What was drawn over a photo, for a retoucher or as a reminder. It never touches the photo's files.
public struct Sketch: Codable, Equatable, Sendable {
    public enum Tool: String, Codable, CaseIterable, Sendable { case pen = "Pen", arrow = "Arrow", circle = "Circle" }

    /// A place in parts of the upright photo, from the top left corner.
    public struct Point: Codable, Equatable, Sendable {
        public var x, y: Double

        /// A hundred-thousandth is less than a pixel, and keeps the file small.
        public init(x: Double, y: Double) {
            func short(_ value: Double) -> Double { (min(max(value, 0), 1) * 100_000).rounded() / 100_000 }
            (self.x, self.y) = (short(x), short(y))
        }

        public init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            self.init(x: try pair.decode(Double.self), y: try pair.decode(Double.self))
        }

        public func encode(to encoder: Encoder) throws {
            var pair = encoder.unkeyedContainer()
            try pair.encode(x)
            try pair.encode(y)
        }
    }

    /// One stroke of the pen, or the first and last place of an arrow or a circle.
    public struct Line: Codable, Equatable, Sendable {
        public var tool: Tool
        public var color: PhotoMarks.Color
        /// In parts of the photo's long side.
        public var width: Double
        public var points: [Point]

        public init(_ tool: Tool, _ color: PhotoMarks.Color, width: Double, points: [Point] = []) {
            (self.tool, self.color, self.width, self.points) = (tool, color, width, points)
        }
    }

    public var lines: [Line]

    public init(_ lines: [Line] = []) { self.lines = lines }

    public var isEmpty: Bool { lines.isEmpty }
}

extension Sketch.Line {
    /// How to draw it, in the pixels of a photo of some size.
    public enum Step: Equatable, Sendable {
        case move(x: Double, y: Double)
        case line(x: Double, y: Double)
        /// Bends towards a place without going through it.
        case curve(x: Double, y: Double, bendX: Double, bendY: Double)
        case oval(x: Double, y: Double, width: Double, height: Double)
    }

    public func steps(width: Double, height: Double) -> [Step] {
        let places = points.map { (x: $0.x * width, y: $0.y * height) }
        guard let first = places.first, let last = places.last, places.count > 1 else { return [] }
        switch tool {
        case .pen:
            // Through the middles between the places, which takes the corners out of a quick stroke.
            var steps: [Step] = [.move(x: first.x, y: first.y)]
            for (place, next) in zip(places.dropFirst(), places.dropFirst(2)) {
                steps.append(.curve(x: (place.x + next.x) / 2, y: (place.y + next.y) / 2, bendX: place.x, bendY: place.y))
            }
            return steps + [.line(x: last.x, y: last.y)]
        case .arrow:
            let (across, down) = (last.x - first.x, last.y - first.y), length = hypot(across, down)
            guard length > 0 else { return [] }
            // A short arrow has a small head.
            let head = min(self.width * max(width, height) * 6, length * 0.5), turn = 0.5
            func wing(_ turn: Double) -> (x: Double, y: Double) {
                let (x, y) = (-across / length * head, -down / length * head)
                return (last.x + x * cos(turn) - y * sin(turn), last.y + x * sin(turn) + y * cos(turn))
            }
            let (left, right) = (wing(turn), wing(-turn))
            return [.move(x: first.x, y: first.y), .line(x: last.x, y: last.y),
                    .move(x: left.x, y: left.y), .line(x: last.x, y: last.y), .line(x: right.x, y: right.y)]
        case .circle:
            return [.oval(x: min(first.x, last.x), y: min(first.y, last.y), width: abs(last.x - first.x), height: abs(last.y - first.y))]
        }
    }

    /// False for a click that slipped a little.
    public func isLarge(width: Double, height: Double) -> Bool {
        let across = points.map(\.x), down = points.map(\.y)
        guard let left = across.min(), let right = across.max(), let top = down.min(), let bottom = down.max() else { return false }
        return hypot((right - left) * width, (bottom - top) * height) > 2 * self.width * max(width, height)
    }
}
