import Foundation
import Library

/// Finds small things on smooth surfaces that may be dust, lint or a hair. It measures only, so it cannot know
/// whether a speck belongs to the product. That is for a closer look to decide.
public struct SpotFinder: Sendable {
    public enum Shape: String, Codable, Sendable { case spot, thread }

    public struct Spot: Codable, Equatable, Sendable {
        public var shape: Shape
        /// In parts of the photo.
        public var area: PhotoFacts.Area
        /// How far it stands out from the surface, for what the surface does by itself. Above 1.
        public var strength: Double

        public init(shape: Shape, area: PhotoFacts.Area, strength: Double) {
            (self.shape, self.area, self.strength) = (shape, area, strength)
        }
    }

    /// The most that are worth a look. A photo with more shows a textured thing, not a dirty one.
    public static let most = 24

    /// - Parameter isWanted: whether a place, in parts of the photo, belongs to what is looked at.
    public static func find(in picture: GrayPicture, isWanted: (Double, Double) -> Bool = { _, _ in true }) -> [Spot] {
        let layer = Layer(width: picture.width, height: picture.height, values: picture.levels.map { Float($0) / 255 })
        var found: [Candidate] = []
        // Fine hairs, specks, and larger crumbs.
        for radius in [1, 3, 7] { found += candidates(in: layer, radius) }
        found.sort { $0.strength > $1.strength }
        var kept: [Candidate] = []
        for candidate in found where !kept.contains(where: { $0.overlaps(candidate) }) {
            let (x, y) = (Double(candidate.left + candidate.right) / 2 / Double(layer.width), Double(candidate.top + candidate.bottom) / 2 / Double(layer.height))
            if isWanted(x, y) { kept.append(candidate) }
        }
        kept = withoutTexture(kept, layer)
        return kept.prefix(most).map { candidate in
            Spot(shape: candidate.isThread ? .thread : .spot,
                 area: PhotoFacts.Area(x: Double(candidate.left) / Double(layer.width), y: Double(candidate.top) / Double(layer.height),
                                       width: Double(candidate.right - candidate.left + 1) / Double(layer.width),
                                       height: Double(candidate.bottom - candidate.top + 1) / Double(layer.height)),
                 strength: Double(candidate.strength))
        }
    }

    private struct Candidate {
        var left, top, right, bottom: Int
        var strength: Float
        var isThread: Bool

        func overlaps(_ other: Candidate) -> Bool {
            left <= other.right + 3 && other.left <= right + 3 && top <= other.bottom + 3 && other.top <= bottom + 3
        }
    }

    /// Many of a kind close together are seeds, sparkles or fabric.
    private static func withoutTexture(_ all: [Candidate], _ layer: Layer) -> [Candidate] {
        let near = Float(max(layer.width, layer.height)) / 14
        return all.filter { one in
            let (x, y) = (Float(one.left + one.right) / 2, Float(one.top + one.bottom) / 2)
            let neighbors = all.count { hypot(Float($0.left + $0.right) / 2 - x, Float($0.top + $0.bottom) / 2 - y) < near }
            return neighbors <= 7
        }
    }

    private static func candidates(in layer: Layer, _ radius: Int) -> [Candidate] {
        let (width, height) = (layer.width, layer.height)
        let around = 3 * radius + 2
        guard width > 12 * radius + 20, height > 12 * radius + 20 else { return [] }
        var gap = layer.blurred(radius)
        let ground = layer.blurred(around)
        for i in gap.values.indices { gap.values[i] -= ground.values[i] }
        var size = gap
        for i in size.values.indices { size.values[i] = abs(size.values[i]) }
        // What the surface does by itself.
        let usual = size.blurred(8 * radius + 8)
        // A hair raises the usual level along its own way, so its weaker parts only have to go on from a strong one.
        var isOpen = [Bool](repeating: false, count: width * height)
        for i in isOpen.indices { isOpen[i] = size.values[i] > max(0.022, 2 * usual.values[i]) && usual.values[i] < 0.05 }
        var all: [Candidate] = []
        // The border is left out, because the means there are lopsided.
        for y in around..<height - around {
            for x in around..<width - around where isOpen[y * width + x] && size.values[y * width + x] > 4 * usual.values[y * width + x] {
                if let one = gather(from: y * width + x, &isOpen, gap, usual, layer, radius) { all.append(one) }
            }
        }
        return all
    }

    private static func gather(from start: Int, _ isOpen: inout [Bool], _ gap: Layer, _ usual: Layer, _ layer: Layer, _ radius: Int) -> Candidate? {
        let width = gap.width, isLight = gap.values[start] > 0
        var waiting = [start], places: [Int] = []
        isOpen[start] = false
        while let i = waiting.popLast() {
            places.append(i)
            // An edge of the product goes on and on.
            if places.count > 6000 * radius { return nil }
            for dy in -1...1 {
                for dx in -1...1 {
                    let j = i + dy * width + dx
                    guard j >= 0, j < isOpen.count, isOpen[j], (gap.values[j] > 0) == isLight else { continue }
                    isOpen[j] = false
                    waiting.append(j)
                }
            }
        }
        guard places.count >= 3 else { return nil }
        let count = Float(places.count)
        var (meanX, meanY, top) = (Float(0), Float(0), Float(0))
        var (left, right, upper, lower) = (Int.max, 0, Int.max, 0)
        for i in places {
            let (x, y) = (i % width, i / width)
            meanX += Float(x) / count
            meanY += Float(y) / count
            top = max(top, abs(gap.values[i]))
            (left, right, upper, lower) = (min(left, x), max(right, x), min(upper, y), max(lower, y))
        }
        var (xx, yy, xy) = (Float(0.08), Float(0.08), Float(0))
        for i in places {
            let (dx, dy) = (Float(i % width) - meanX, Float(i / width) - meanY)
            xx += dx * dx / count
            yy += dy * dy / count
            xy += dx * dy / count
        }
        let middle = (xx + yy) / 2, spread = (((xx - yy) / 2) * ((xx - yy) / 2) + xy * xy).squareRoot()
        let length = (12 * (middle + spread)).squareRoot()
        // A bent hair is long for the area it covers, however it lies.
        let thickness = count / max(length, Float(max(right - left, lower - upper)), 1)
        let isThread = length > 5 * thickness && length > Float(6 * radius + 12)
        // Neither a line nor a speck: a patch of shine or shade.
        if !isThread, length > Float(9 * radius + 6) { return nil }
        guard isApart(places, isThread, meanX, meanY, length, thickness, top, isLight, layer, radius) else { return nil }
        let strength = top / max(0.022, 4 * usual.values[start])
        return Candidate(left: left, top: upper, right: right, bottom: lower, strength: strength, isThread: isThread)
    }

    /// Whether the surface is the same on all sides. An edge has another surface behind it, and is no speck.
    private static func isApart(_ places: [Int], _ isThread: Bool, _ x: Float, _ y: Float, _ length: Float, _ thickness: Float,
                                _ top: Float, _ isLight: Bool, _ layer: Layer, _ radius: Int) -> Bool {
        let width = layer.width
        if isThread {
            // On both sides of a few places along it, in whichever direction it runs there.
            let away = thickness / 2 + Float(radius) * 2 + 2, sorted = places.sorted()
            let steps = (1...15).compactMap { part -> Float? in
                let i = sorted[sorted.count * part / 16], (px, py) = (Float(i % width), Float(i / width))
                return (0..<4).compactMap { turn -> Float? in
                    let (dx, dy) = (cos(Float(turn) * .pi / 4) * away, sin(Float(turn) * .pi / 4) * away)
                    guard let one = layer.value(px + dx, py + dy), let two = layer.value(px - dx, py - dy) else { return nil }
                    return abs(one - two)
                }.max()
            }
            return steps.count > 8 && steps.sorted()[steps.count / 2] < top * 0.7
        }
        let away = length / 2 + Float(radius) * 2 + 2
        let ring = (0..<12).compactMap { step -> Float? in
            let turn = Float(step) * .pi / 6
            return layer.value(x + cos(turn) * away, y + sin(turn) * away)
        }
        guard ring.count >= 10, let low = ring.min(), let high = ring.max() else { return false }
        return high - low < top * 0.9
    }
}

/// How far the writing on a label is from level.
public enum LabelTilt {
    public struct Line: Sendable {
        /// Degrees. Positive is clockwise.
        public var angle: Double
        /// In parts of the photo's width.
        public var length: Double

        public init(angle: Double, length: Double) { (self.angle, self.length) = (angle, length) }
    }

    /// Nil if it is level, or if it lies at an angle on purpose.
    public static func find(in lines: [Line]) -> Double? {
        // Short words are measured too roughly.
        let long = lines.filter { $0.length > 0.05 && abs($0.angle) < 12 }
        guard long.count * 2 > lines.filter({ $0.length > 0.05 }).count else { return nil }
        let sorted = long.sorted { $0.angle < $1.angle }, half = sorted.reduce(0) { $0 + $1.length } / 2
        var sum = 0.0
        guard let middle = sorted.first(where: { sum += $0.length; return sum >= half })?.angle else { return nil }
        // Lines that disagree are on a round bottle, or in handwriting.
        let isAgreed = Blocks.middle(sorted.map { abs($0.angle - middle) }) < 0.5
        // One line alone is read up to 1.7 degrees wrong, the middle of three only a third of a degree.
        return isAgreed && abs(middle) >= (long.count < 3 ? 2 : 0.5) && abs(middle) <= 7 ? middle : nil
    }

    public static func words(_ angle: Double) -> String { "The label is tilted \(SetCheck.tenths(abs(angle)))° \(angle > 0 ? "clockwise" : "counterclockwise")" }
}
