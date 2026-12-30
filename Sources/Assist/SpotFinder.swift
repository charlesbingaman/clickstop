import Foundation
import Library
import Words

/// Finds small things on smooth surfaces that may be dust, lint or a hair. It measures only, so it cannot know
/// whether a speck belongs to the product. That is for a closer look to decide.
public enum SpotFinder {
    public enum Shape: Sendable { case spot, thread }

    public struct Spot: Equatable, Sendable {
        public var shape: Shape
        /// In parts of the photo.
        public var area: PhotoFacts.Area
        /// How far it stands out from the surface, for what the surface does by itself. The higher, the clearer.
        public var strength: Double
        /// Clear enough to be shown. The others only help to recognize a place again.
        public var isClear = true
        /// One of many alike: print, or the surface itself.
        public var isCommon = false

        /// About the same place in another photo of the set, also after a small bump.
        func isNear(_ other: Spot) -> Bool { hypot(area.centerX - other.area.centerX, area.centerY - other.area.centerY) < 0.008 }
    }

    public struct Result: Equatable, Sendable {
        public var spots: [Spot] = []
        /// The surface has so many specks of its own that dust cannot be told from them.
        public var isSpeckled = false

        public init() {}

        /// What is worth a look, the clearest first.
        /// - Parameter approved: what was found in the approved photo of the set. What was there already is no news.
        public func places(besides approved: Result? = nil) -> [Spot] {
            let clear = spots.filter(\.isClear).sorted { $0.strength > $1.strength }
            let new = approved.map { approved in clear.filter { spot in !approved.spots.contains { $0.isNear(spot) } } } ?? clear
            // The same view as in the approved photo: even among a thousand specks of the surface, the new ones stand out.
            if approved != nil, new.count <= most { return new }
            let rare = new.filter { !$0.isCommon }
            return Array((isSpeckled && rare.count > most ? rare.filter { $0.shape == .thread } : rare).prefix(most))
        }
    }

    /// The most that are worth a look.
    public static let most = 12
    /// As many alike are the surface itself: enamel, stone, bread.
    private static let ofTheSurface = 24
    /// As many alike with hard contrast are printed: the minutes of a watch, the letters of a word.
    private static let printed = 5

    /// - Parameter isWanted: whether a place, in parts of the photo, belongs to what is looked at.
    public static func find(in picture: GrayPicture, isWanted: (Double, Double) -> Bool = { _, _ in true }) -> Result {
        let layer = Layer(width: picture.width, height: picture.height, values: picture.levels.map { Float($0) / 255 })
        let (width, height) = (Double(layer.width), Double(layer.height))
        let lines = threads(in: layer).filter { isWanted(Double($0.x) / width, Double($0.y) / height) }
        var result = Result()
        for line in lines {
            let isCommon = line.length < 120 && lines.count { line.isLike($0) } > printed
            result.spots.append(Spot(shape: .thread, area: area(line.left, line.top, line.right, line.bottom, layer), strength: Double(line.strength), isCommon: isCommon))
        }
        let marks = apart([1, 2, 4, 7].flatMap { specks(in: layer, $0) }).filter { mark in
            // A speck at the end of a hair is the hair.
            isWanted(Double(mark.x) / width, Double(mark.y) / height)
                && !lines.contains { mark.x > $0.left - 4 && mark.x < $0.right + 4 && mark.y > $0.top - 4 && mark.y < $0.bottom + 4 }
        }
        for mark in marks where mark.isApart {
            let alike = marks.filter { mark.isLike($0) }, isClear = mark.strength > 1 && mark.unrest < 0.4
            // The mark itself is one of them.
            let isSurface = alike.count(where: \.isApart) > ofTheSurface + 1, isPrint = alike.count > printed && abs(mark.depth) > 0.45
            if isClear, isSurface { result.isSpeckled = true }
            result.spots.append(Spot(shape: .spot, area: area(mark.x - mark.reach, mark.y - mark.reach, mark.x + mark.reach, mark.y + mark.reach, layer),
                                     strength: Double(mark.strength), isClear: isClear, isCommon: isSurface || isPrint))
        }
        return result
    }

    private static func area(_ left: Int, _ top: Int, _ right: Int, _ bottom: Int, _ layer: Layer) -> PhotoFacts.Area {
        let (width, height) = (Double(layer.width), Double(layer.height))
        return PhotoFacts.Area(x: Double(left) / width, y: Double(top) / height, width: Double(right - left + 1) / width, height: Double(bottom - top + 1) / height)
    }

    // MARK: Specks

    private struct Mark {
        var x, y, radius, reach: Int
        /// Lighter than the surface if positive.
        var depth: Float
        var size: Float
        /// The depth, for how much the surface around it changes by itself. 1 is enough to be seen as a speck.
        var strength: Float
        /// The strongest thing in the surface around it, for its own depth.
        var unrest: Float
        /// Nearly good enough. What stands in a crowd, such as the minutes of a watch, is not.
        var isApart: Bool { strength > 0.66 && unrest < 0.6 }

        func isLike(_ other: Mark) -> Bool {
            (depth > 0) == (other.depth > 0) && abs(log(depth / other.depth)) < 0.35 && abs(log(size / other.size)) < 0.35
        }
    }

    /// The clearest of those that are about the same place.
    private static func apart(_ all: [Mark]) -> [Mark] {
        var kept: [Mark] = []
        for mark in all.sorted(by: { $0.strength > $1.strength }) {
            let isNew = kept.allSatisfy { other in
                hypot(Float(mark.x - other.x), Float(mark.y - other.y)) > Float(4 * max(mark.radius, other.radius) + 4)
            }
            if isNew { kept.append(mark) }
        }
        return kept
    }

    /// Everything of about this size that stands alone on a calm surface. The surface is judged on a ring around it.
    private static func specks(in layer: Layer, _ radius: Int) -> [Mark] {
        let (width, height) = (layer.width, layer.height)
        let inner = 3 * radius + 3, outer = Int(4.5 * Float(radius)) + 9, border = outer + 2
        guard width > 2 * border + 1, height > 2 * border + 1 else { return [] }
        // As fine as the speck itself, so that the noise of a high ISO does not count against a larger one.
        let fine = layer.blurred(max(1, radius * 3 / 4))
        var gap = layer.blurred(radius)
        let ground = layer.blurred(3 * radius + 2)
        for i in gap.values.indices { gap.values[i] = abs(gap.values[i] - ground.values[i]) }
        var ring: [(offset: Int, x: Float, y: Float)] = []
        for y in -outer...outer {
            for x in -outer...outer where (inner * inner + 1...outer * outer).contains(x * x + y * y) { ring.append((y * width + x, Float(x), Float(y))) }
        }
        let count = Float(ring.count), spread = ring.reduce(0) { $0 + $1.x * $1.x }
        var found: [Mark] = []
        gap.values.withUnsafeBufferPointer { gap in
            fine.values.withUnsafeBufferPointer { fine in
                func isTop(_ i: Int) -> Bool {
                    for dy in -radius - 1...radius + 1 {
                        for dx in -radius - 1...radius + 1 where gap[i + dy * width + dx] > gap[i] { return false }
                    }
                    return true
                }
                for y in border..<height - border {
                    for x in border..<width - border where gap[y * width + x] > 0.03 && isTop(y * width + x) {
                        let i = y * width + x
                        // The surface may get lighter to one side.
                        var (level, slopeX, slopeY) = (Float(0), Float(0), Float(0))
                        for place in ring {
                            let value = fine[i + place.offset]
                            level += value
                            slopeX += value * place.x
                            slopeY += value * place.y
                        }
                        (level, slopeX, slopeY) = (level / count, slopeX / spread, slopeY / spread)
                        let depth = fine[i] - level
                        guard abs(depth) >= 0.05 else { continue }
                        var (sum, top) = (Float(0), Float(0))
                        for place in ring {
                            let rest = fine[i + place.offset] - level - slopeX * place.x - slopeY * place.y
                            sum += rest * rest
                            top = max(top, abs(rest))
                        }
                        let strength = abs(depth) / ((sum / count).squareRoot() + 0.006) / 12, unrest = top / abs(depth)
                        // Weaker ones are only counted, to know how many there are of a kind.
                        guard strength > 0.4, unrest < 1 else { continue }
                        // A bright light on something glossy is a reflection.
                        if depth > 0, fine[i] > 0.75 { continue }
                        // How far it goes until half its depth is gone, in eight directions.
                        var (short, long, mean) = (Float(outer), Float(0), Float(0))
                        for turn in 0..<8 {
                            let (dx, dy) = (cos(Float(turn) * .pi / 4), sin(Float(turn) * .pi / 4))
                            var way: Float = 1
                            while way < Float(outer), (fine[i + Int((dy * way).rounded()) * width + Int((dx * way).rounded())] - level) / depth >= 0.5 { way += 1 }
                            (short, long, mean) = (min(short, way), max(long, way), mean + way / 8)
                        }
                        guard long < 3.2 * short + 2 else { continue }
                        found.append(Mark(x: x, y: y, radius: radius, reach: Int(long) + 1, depth: depth, size: mean, strength: strength, unrest: unrest))
                    }
                }
            }
        }
        return found
    }

    // MARK: Hairs

    private struct Line {
        var left, top, right, bottom: Int
        var length, depth: Float
        var isDark: Bool
        var strength: Float
        var x: Int { (left + right) / 2 }
        var y: Int { (top + bottom) / 2 }

        func isLike(_ other: Line) -> Bool {
            isDark == other.isDark && abs(log(depth / other.depth)) < 0.4 && abs(log(length / other.length)) < 0.4
        }
    }

    /// The middle of a line at one pixel, and what is beside it.
    private struct Step {
        var place: Int
        var depth, side: Float
        /// How much the surface beside it changes, and how much of the line is left four pixels from its middle. For its depth.
        var unrest, width: Float
        var isDark: Bool
    }

    /// Thin bent lines with a loose end, and the same calm surface on both sides.
    private static func threads(in layer: Layer) -> [Line] {
        let (width, height) = (layer.width, layer.height), border = 16
        guard width > 4 * border, height > 4 * border else { return [] }
        let steps = ridges(in: layer, border)
        var index = [Int32](repeating: -1, count: width * height)
        for (number, step) in steps.enumerated() { index[step.place] = Int32(number) }
        var lines: [Line] = []
        for start in steps.indices where index[steps[start].place] >= 0 {
            let isDark = steps[start].isDark
            var waiting = [start], line: [Step] = []
            index[steps[start].place] = -1
            while let one = waiting.popLast() {
                line.append(steps[one])
                // A gap of two pixels does not end a hair.
                for dy in -3...3 {
                    for dx in -3...3 {
                        let next = steps[one].place + dy * width + dx
                        guard next >= 0, next < index.count, index[next] >= 0, steps[Int(index[next])].isDark == isDark else { continue }
                        waiting.append(Int(index[next]))
                        index[next] = -1
                    }
                }
            }
            if let hair = hair(line, layer) { lines.append(hair) }
        }
        return lines
    }

    private static func hair(_ line: [Step], _ layer: Layer) -> Line? {
        let width = layer.width
        guard line.count >= 27 else { return nil }
        func middle(_ values: [Float], _ part: Double = 0.5) -> Float { values.sorted()[Int(Double(values.count - 1) * part)] }
        let depth = middle(line.map(\.depth))
        guard depth >= 0.045, middle(line.map(\.unrest)) < 0.5, middle(line.map(\.unrest), 0.8) < 0.8, middle(line.map(\.width)) < 0.35 else { return nil }
        let places = line.map { (x: Float($0.place % width), y: Float($0.place / width)) }, count = Float(places.count)
        let x = places.reduce(0) { $0 + $1.x } / count, y = places.reduce(0) { $0 + $1.y } / count
        var (xx, yy, xy) = (Float(0), Float(0), Float(0))
        for place in places {
            xx += (place.x - x) * (place.x - x)
            yy += (place.y - y) * (place.y - y)
            xy += (place.x - x) * (place.y - y)
        }
        // Along its longest direction, and across.
        let turn = atan2(2 * xy, xx - yy) / 2, (c, s) = (cos(turn), sin(turn))
        let along = places.map { ($0.x - x) * c + ($0.y - y) * s }, across = places.map { ($0.y - y) * c - ($0.x - x) * s }
        let first = along.indices.min { along[$0] < along[$1] }!, last = along.indices.max { along[$0] < along[$1] }!
        let length = along[last] - along[first], bend = across.max()! - across.min()!
        // A straight one is an edge, a scratch or print. A bush of lines is a structure.
        guard length >= 45, bend > 0.05 * length, count < 4 * length else { return nil }
        // Something that goes on behind both ends is part of the product. On a circle around a loose end, the line is met once.
        let looseEnds = [first, last].count { end in
            let side = line[end].side
            var meets = 0, wasOn = false, isFirstOn = false
            for turn in 0..<32 {
                let angle = Float(turn) * .pi / 16
                guard let value = layer.value(places[end].x + cos(angle) * 9, places[end].y + sin(angle) * 9) else { return false }
                let isOn = (line[0].isDark ? side - value : value - side) > 0.4 * depth
                if turn == 0 { isFirstOn = isOn }
                if isOn, !wasOn { meets += 1 }
                wasOn = isOn
            }
            return meets - (wasOn && isFirstOn && meets > 1 ? 1 : 0) <= 1
        }
        guard looseEnds > 0 else { return nil }
        // A bright line on something glossy is a reflection.
        if !line[0].isDark, middle(line.map(\.side)) + depth > 0.75 { return nil }
        let left = places.map(\.x).min()!, right = places.map(\.x).max()!, top = places.map(\.y).min()!, bottom = places.map(\.y).max()!
        return Line(left: Int(left), top: Int(top), right: Int(right), bottom: Int(bottom), length: length, depth: depth, isDark: line[0].isDark, strength: 1 + depth / 0.045)
    }

    /// Every pixel in the middle of a thin line. How the brightness bends says where a line is and which way it runs.
    private static func ridges(in layer: Layer, _ border: Int) -> [Step] {
        let (width, height) = (layer.width, layer.height)
        let sigma: Float = 1.6, reach = 6
        var smooth = (-reach...reach).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
        let sum = smooth.reduce(0, +)
        smooth = smooth.map { $0 / sum }
        let wide = sigma * sigma
        let slope: [Float] = (-reach...reach).map { -Float($0) / wide * smooth[$0 + reach] }
        let bend: [Float] = (-reach...reach).map { (place: Int) -> Float in
            let near = Float(place * place) / wide - 1
            return near / wide * smooth[place + reach]
        }
        let xx = layer.filtered(bend, smooth), yy = layer.filtered(smooth, bend), xy = layer.filtered(slope, slope)
        var strength = [Float](repeating: 0, count: width * height)
        let scale = sigma * sigma * 1.6
        for i in strength.indices {
            let half = (xx[i] - yy[i]) / 2, turn = (half * half + xy[i] * xy[i]).squareRoot(), mean = (xx[i] + yy[i]) / 2
            let big = abs(mean) + turn
            // Bent in one direction only, or it is a dot.
            if abs(abs(mean) - turn) < 0.5 * big { strength[i] = big * scale }
        }
        var steps: [Step] = []
        layer.values.withUnsafeBufferPointer { values in
            for y in border..<height - border {
                for x in border..<width - border {
                    let i = y * width + x, own = strength[i]
                    guard own > 0.02 else { continue }
                    let isDark = xx[i] + yy[i] > 0
                    // Across the line.
                    let turn = atan2(2 * xy[i], xx[i] - yy[i]) / 2
                    let (dx, dy) = isDark ? (cos(turn), sin(turn)) : (-sin(turn), cos(turn))
                    let next = Int(dy.rounded()) * width + Int(dx.rounded())
                    guard own >= strength[i + next], own >= strength[i - next] else { continue }
                    func value(_ way: Float) -> Float { values[i + Int((dy * way).rounded()) * width + Int((dx * way).rounded())] }
                    let one = (value(5) + value(6.5) + value(8)) / 3, two = (value(-5) + value(-6.5) + value(-8)) / 3
                    let depth = isDark ? min(one, two) - values[i] : values[i] - max(one, two)
                    guard depth > 0.02, abs(one - two) < 0.6 * depth else { continue }
                    var beside: [Float] = []
                    for way in [Float(5), 7, 9, 11, 14] { beside += [value(way), value(-way)] }
                    beside.sort()
                    let side = (beside[4] + beside[5]) / 2
                    steps.append(Step(place: i, depth: depth, side: side, unrest: (beside[9] - beside[0]) / depth,
                                      width: max(abs(value(4) - side), abs(value(-4) - side)) / depth, isDark: isDark))
                }
            }
        }
        return steps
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

    public static func words(_ angle: Double) -> String { loc("The label is tilted \(SetCheck.tenths(abs(angle)))° \(angle > 0 ? loc("clockwise") : loc("counterclockwise"))") }
}
