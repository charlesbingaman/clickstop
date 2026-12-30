import Foundation

/// Joins photos of different exposure into one that shows both the light and the dark parts.
public final class Bracket {
    public struct Check: Sendable, Equatable {
        /// The parts of the picture that are white even in the darkest photo, and black even in the brightest.
        public var burnt = 0.0, blocked = 0.0
        /// The part where something moved. It comes from one photo there.
        public var moved = 0.0

        public init() {}
    }

    /// What is lost at each place, on a grid: 1 for white in every photo, 2 for black in every photo, 3 for movement, and else 0.
    public struct Map: Sendable, Equatable {
        public let width, height: Int
        public let kind: [UInt8]
    }

    public private(set) var count = 0
    public private(set) var strays: [Int] = []

    /// The one that the others lie on. It has the middle exposure.
    private var first: Sheet?
    /// Those that have their place, small.
    private var placed: [(gray: GrayMap, move: Move)] = []
    private var sums: [Sheet] = []
    /// The lowest and the highest level that each pixel has in any photo.
    private var lowest: GrayMap?, highest: GrayMap?
    private var ghosts: GrayMap?

    static let white: Float = 0.985, black: Float = 0.03

    public init() {}

    /// The photo with the middle exposure comes first, and then the others, those with almost the same exposure before those further off.
    @discardableResult
    public func add(_ photo: Sheet) -> Move? {
        count += 1
        let gray = photo.gray.shrunk(to: Aligner.pixels)
        guard let first else {
            self.first = photo
            placed = [(gray, Move())]
            (lowest, highest) = (GrayMap(photo.width, photo.height, 1), GrayMap(photo.width, photo.height))
            ghosts = GrayMap(photo.width, photo.height)
            join(photo, ghosts: nil)
            return Move()
        }
        guard photo.width == first.width, photo.height == first.height, let move = place(of: gray) else {
            strays.append(count - 1)
            return nil
        }
        placed.append((gray, move))
        let laid = photo.moved(move)
        join(laid, ghosts: Self.ghosts(in: laid, beside: first))
        return move
    }

    /// Where a photo lies on the first one. A very dark one may show nothing that the first one shows too, but its neighbor does.
    private func place(of gray: GrayMap) -> Move? {
        let level = Self.mean(gray), near = placed.sorted { abs(Self.mean($0.gray) - level) < abs(Self.mean($1.gray) - level) }
        for other in near {
            if let step = Self.move(from: other.gray, to: gray) { return other.move.then(step) }
        }
        // Too dark or too bright to tell: then it is taken to lie where its neighbor does, as on a tripod.
        guard let nearest = near.first, Self.known(gray) < 0.03 else { return nil }
        return nearest.move
    }

    private static func mean(_ map: GrayMap) -> Float { (0..<map.count).reduce(Float(0)) { $0 + map.levels[$1] } / Float(max(map.count, 1)) }

    /// The part of a photo that is neither white nor black.
    private static func known(_ map: GrayMap) -> Double { Double((0..<map.count).count { map.levels[$0] > 0.01 && map.levels[$0] < 0.97 }) / Double(max(map.count, 1)) }

    /// Two exposures of one thing differ in brightness, but what is brighter in one is brighter in the other.
    private static func move(from first: GrayMap, to other: GrayMap) -> Move? {
        let levels = Tones.matching(other, to: first)
        func known(_ map: GrayMap, _ table: [Float]?) -> GrayMap {
            let result = GrayMap(map.width, map.height), (source, target, width) = (map.levels, result.levels, map.width)
            rows(map.height) { y in
                for i in y * width..<(y + 1) * width {
                    let level = source[i]
                    target[i] = level < 0.01 || level > 0.97 ? -1 : table.map { $0[Int(level * 255)] } ?? level
                }
            }
            return result
        }
        return Aligner.move(from: known(first, nil), to: known(other, levels))
    }

    /// Where a photo does not show what the first one does, from 0 to 1. Nil if it does everywhere.
    private static func ghosts(in photo: Sheet, beside first: Sheet) -> GrayMap? {
        // Small enough that the edges of things do not count where the photos are off by a pixel.
        let a = first.gray.shrunk(to: 700), whole = photo.gray, b = whole.shrunk(to: 700), width = a.width
        guard let usual = Tones.usual(of: b, for: a) else { return nil }
        let miss = GrayMap(a.width, a.height), (one, other, target) = (a.levels, b.levels, miss.levels), size = Float(photo.width) / Float(width)
        /// Where a photo ends, or just before it, it is not different but absent.
        func isThere(_ x: Int, _ y: Int) -> Bool {
            [(-1, -1), (2, -1), (-1, 2), (2, 2)].allSatisfy { dx, dy in
                let place = (Int(Float(x + dx) * size), Int(Float(y + dy) * size))
                return place.0 < 0 || place.1 < 0 || place.0 >= photo.width || place.1 >= photo.height || photo.pixels[place.1 * photo.width + place.0].w > 0.98
            }
        }
        /// What the other one usually has where the first one has this.
        func level(_ first: Float) -> (value: Float, spread: Float)? { usual[Int(min(max(first, 0), 1) * 63)] }
        rows(a.height) { y in
            for i in y * width..<(y + 1) * width {
                // What is white or black in the first one says nothing about the other.
                guard one[i] > 0.04, one[i] < 0.96, other[i] > 0.004, let spread = level(one[i])?.spread, isThere(i - y * width, y) else { continue }
                // At an edge a pixel is a mix of both sides, and each exposure mixes them in its own way. Anything between the two sides is right there.
                var (least, most) = (one[i], one[i])
                for down in max(y - 1, 0)...min(y + 1, a.height - 1) {
                    for x in max(i - y * width - 1, 0)...min(i - y * width + 1, width - 1) { (least, most) = (min(least, one[down * width + x]), max(most, one[down * width + x])) }
                }
                let low = least > 0.04 ? level(least)?.value ?? 0 : 0, high = most < 0.96 ? level(most)?.value ?? 1 : 1
                target[i] = min(max(max(low - other[i], other[i] - high) - spread * 3, 0) * 12, 1)
            }
        }
        let soft = miss.blurred(4), marked = GrayMap(a.width, a.height), (found, mark) = (soft.levels, marked.levels)
        var isAny = false
        for i in 0..<a.count where found[i] > 0.4 { (mark[i], isAny) = (1, true) }
        guard isAny else { return nil }
        // A little more than was found, with a soft edge.
        let wide = marked.blurred(7), wider = wide.levels
        for i in 0..<a.count { wider[i] = min(wider[i] * 6, 1) }
        let edge = wide.blurred(2), result = GrayMap(photo.width, photo.height), (small, large, high) = (edge.levels, result.levels, edge.height)
        let across = Float(edge.width) / Float(photo.width), down = Float(edge.height) / Float(photo.height), wideRow = photo.width
        rows(photo.height) { y in
            let place = min(max((Float(y) + 0.5) * down - 0.5, 0), Float(high - 1)), top = min(Int(place), max(high - 2, 0)), part = place - Float(top)
            for x in 0..<wideRow {
                let at = min(max((Float(x) + 0.5) * across - 0.5, 0), Float(width - 1)), left = min(Int(at), width - 2), aside = at - Float(left), i = top * width + left
                let above = small[i] + (small[i + 1] - small[i]) * aside, below = small[i + width] + (small[i + width + 1] - small[i + width]) * aside
                large[y * wideRow + x] = above + (below - above) * part
            }
        }
        return result
    }

    /// Every pixel counts by how well it is exposed, by its contrast and by its color (Mertens, Kautz and Van Reeth, 2007).
    private func join(_ photo: Sheet, ghosts: GrayMap?) {
        let (width, height) = (photo.width, photo.height), weighted = Sheet(width, height)
        let (source, target, low, high, all) = (photo.pixels, weighted.pixels, lowest!.levels, highest!.levels, self.ghosts!.levels), ghost = ghosts?.levels
        rows(height) { y in
            for x in 0..<width {
                let i = y * width + x, color = source[i]
                guard color.w > 0.98 else {
                    // Past the edge of one photo nobody knows what it would have held, so nothing is said to be lost there.
                    (low[i], high[i]) = (0, 1)
                    continue
                }
                let level = color.brightness, brightest = max(color.x, color.y, color.z)
                func beside(_ place: Int) -> Float { source[place].w > 0.98 ? source[place].brightness : level }
                let sides = beside(x > 0 ? i - 1 : i) + beside(x < width - 1 ? i + 1 : i)
                let ends = beside(y > 0 ? i - width : i) + beside(y < height - 1 ? i + width : i)
                let edge = 4 * level - sides - ends
                /// The squares of the three colors together.
                func square(_ pixel: Sheet.Pixel) -> Float { pixel.x * pixel.x + pixel.y * pixel.y + pixel.z * pixel.z }
                let mean = (color.x + color.y + color.z) / 3
                let spread = (square(color - mean) / 3).squareRoot(), exposed = exp(-square(color - 0.5) / 0.08)
                var weight = (abs(edge) + 0.02) * (spread + 0.05) * exposed + 1e-6
                if let ghost {
                    weight *= 1 - ghost[i]
                    all[i] = max(all[i], ghost[i])
                }
                // White and black are measured where nothing moved, or a passer-by would be missing detail.
                (low[i], high[i]) = (min(low[i], brightest), max(high[i], level))
                target[i] = color * weight
                target[i].w = weight
            }
        }
        // The levels of the colors as they are, and the weights beside them.
        let plain = Pyramid(photo, depth: Pyramid.depth(width, height)).levels
        var weights = weighted
        for (number, level) in plain.enumerated() {
            if number > 0 { weights = weights.halved() }
            let sum = number < sums.count ? sums[number] : Sheet(level.width, level.height), (to, from, count, row) = (sum.pixels, level.pixels, weights.pixels, level.width)
            rows(level.height) { y in
                for i in y * row..<(y + 1) * row {
                    // Where this photo ends, it has nothing to say.
                    let weight = from[i].w > 0.5 ? count[i].w : 0
                    var part = from[i] * weight
                    part.w = weight
                    to[i] += part
                }
            }
            if number >= sums.count { sums.append(sum) }
        }
    }

    public func picture() -> Sheet? {
        guard !sums.isEmpty else { return nil }
        return Pyramid.joined(sums.map { sum in
            let level = Sheet(sum.width, sum.height), (from, to, width) = (sum.pixels, level.pixels, sum.width)
            rows(sum.height) { y in for i in y * width..<(y + 1) * width { to[i] = from[i] / max(from[i].w, 1e-12) } }
            return level
        })
    }

    // MARK: Checking

    public func check() -> Check {
        guard let lowest, let highest, let ghosts, lowest.count > 0 else { return Check() }
        var burnt = 0, blocked = 0, moved = 0
        for i in 0..<lowest.count {
            if lowest.levels[i] >= Self.white { burnt += 1 } else if highest.levels[i] <= Self.black { blocked += 1 }
            if ghosts.levels[i] > 0.5 { moved += 1 }
        }
        let all = Double(lowest.count)
        var check = Check()
        (check.burnt, check.blocked, check.moved) = (Double(burnt) / all, Double(blocked) / all, Double(moved) / all)
        return check
    }

    public func map() -> Map? {
        guard let lowest, let highest, let ghosts else { return nil }
        let step = max(max(lowest.width, lowest.height) / 640, 1), wide = lowest.width / step, high = lowest.height / step
        return Map(width: wide, height: high, kind: (0..<wide * high).map { cell in
            var burnt = 0, blocked = 0, moved = 0
            for y in 0..<step {
                for x in 0..<step {
                    let i = (cell / wide * step + y) * lowest.width + cell % wide * step + x
                    if lowest.levels[i] >= Self.white { burnt += 1 }
                    if highest.levels[i] <= Self.black { blocked += 1 }
                    if ghosts.levels[i] > 0.5 { moved += 1 }
                }
            }
            let half = (step * step + 1) / 2
            return burnt >= half ? 1 : blocked >= half ? 2 : moved >= half ? 3 : 0
        })
    }
}

/// How the brightness of one photo goes with that of another, learned from the two themselves. Each camera has a curve of its own, so the exposure alone does not say it.
enum Tones {
    /// For each of 256 levels of `other` the one that as many pixels of `first` are below.
    static func matching(_ other: GrayMap, to first: GrayMap) -> [Float] {
        func shares(_ map: GrayMap) -> [Float] {
            var counts = [Int](repeating: 0, count: 256), sum = 0
            for i in 0..<map.count { counts[Int(min(max(map.levels[i], 0), 1) * 255)] += 1 }
            return counts.map { count in
                sum += count
                return (Float(sum) - Float(count) / 2) / Float(max(map.count, 1))
            }
        }
        let (from, to) = (shares(other), shares(first))
        var place = 0
        return from.map { share in
            while place < 255, to[place] < share { place += 1 }
            guard place > 0, to[place] > to[place - 1] else { return Float(place) / 255 }
            return (Float(place) - (to[place] - share) / (to[place] - to[place - 1])).clamped(0, 255) / 255
        }
    }

    /// For each of 64 levels of `first` what `other` usually has in the same place, and how far it is usually off.
    static func usual(of other: GrayMap, for first: GrayMap) -> [(value: Float, spread: Float)?]? {
        guard other.count == first.count else { return nil }
        var values = [[Float]](repeating: [], count: 64)
        for i in 0..<first.count where other.levels[i] > 0 { values[Int(min(max(first.levels[i], 0), 1) * 63)].append(other.levels[i]) }
        return values.map { values in
            guard values.count >= 40 else { return nil }
            let sorted = values.sorted(), middle = sorted[sorted.count / 2], off = values.map { abs($0 - middle) }.sorted()
            return (middle, max(off[off.count / 2], 0.012))
        }
    }
}

extension Float {
    fileprivate func clamped(_ low: Float, _ high: Float) -> Float { min(max(self, low), high) }
}
