import Foundation

/// Where a place of the first photo is in another one: shifted, turned, and larger or smaller, as a lens changes its angle of view a little when it focuses.
/// Places count from the middle of the picture, in parts of its long side.
public struct Move: Equatable, Sendable {
    /// Size and turn together, as `across + i * down`.
    public var across = 1.0, down = 0.0
    public var x = 0.0, y = 0.0

    public init() {}

    public init(scale: Double = 1, degrees: Double = 0, x: Double = 0, y: Double = 0) {
        let angle = degrees * .pi / 180
        (across, down, self.x, self.y) = (scale * cos(angle), scale * sin(angle), x, y)
    }

    public var scale: Double { (across * across + down * down).squareRoot() }
    public var degrees: Double { atan2(down, across) * 180 / .pi }

    @inline(__always) func place(_ place: SIMD2<Float>) -> SIMD2<Float> {
        let (a, b) = (Float(across), Float(down))
        return SIMD2(a * place.x - b * place.y + Float(x), b * place.x + a * place.y + Float(y))
    }

    /// First this one and then the other.
    public func then(_ next: Move) -> Move {
        var both = Move()
        both.across = next.across * across - next.down * down
        both.down = next.down * across + next.across * down
        both.x = next.across * x - next.down * y + next.x
        both.y = next.down * x + next.across * y + next.y
        return both
    }

    /// How far it moves a corner of the picture, in parts of the long side.
    var reach: Double {
        [(-0.5, -0.5), (0.5, -0.5), (-0.5, 0.5), (0.5, 0.5)].map { px, py in
            let dx = across * px - down * py + x - px, dy = down * px + across * py + y - py
            return (dx * dx + dy * dy).squareRoot()
        }.max() ?? 0
    }
}

/// Finds how two photos of the same thing lie on each other.
enum Aligner {
    /// Of the pictures that are compared. Places are found to a small part of a pixel.
    static let pixels = 900

    /// - Parameters:
    ///   - first: and `other`, both as bright as each other. What is below 0 is not known.
    ///   - start: where to begin.
    /// - Returns: nil if they do not fit, as with nothing to hold on to.
    static func move(from first: GrayMap, to other: GrayMap, start: Move = Move()) -> Move? {
        var levels = [(first, other)]
        while let last = levels.last, min(last.0.width, last.0.height) > 48 { levels.append((halved(last.0), halved(last.1))) }
        var move = start
        for (level, pair) in levels.enumerated().reversed() {
            guard let better = refined(move, pair.0, pair.1, rounds: level == 0 ? 8 : 20) else { return nil }
            move = better
        }
        // A tripod slips by a little and hands by some percent. Anything beyond that is a mistake.
        guard (0.8...1.25).contains(move.scale), abs(move.degrees) < 12, move.reach < 0.35 else { return nil }
        guard let before = misfit(start, first, other), let after = misfit(move, first, other) else { return nil }
        let best = after < before ? move : start, small = levels.last { max($0.0.width, $0.0.height) >= 200 } ?? levels[0]
        guard let likeness = likeness(best, small.0, small.1), likeness > alike else { return nil }
        return best
    }

    /// Real stacks and brackets reach 0.84 and more, less where people walk through, and photos of different things stay below 0.1.
    static let alike: Float = 0.3

    /// How much the shapes in both are the same, from -1 to 1. Only shapes count, not which side of the picture is brighter.
    static func likeness(_ move: Move, _ first: GrayMap, _ other: GrayMap) -> Float? {
        let (width, height) = (first.width, first.height), long = Float(max(width, height)), middle = SIMD2(Float(width - 1), Float(height - 1)) / 2, reach = max(max(width, height) / 40, 2)
        func at(_ x: Int, _ y: Int) -> Float? {
            let to = move.place(SIMD2(Float(x) - middle.x, Float(y) - middle.y) / long) * long + middle, left = Int(to.x.rounded()), top = Int(to.y.rounded())
            guard left >= 0, top >= 0, left < width, top < height, other[left, top] >= 0 else { return nil }
            return other[left, top]
        }
        var (both, one, two, count) = (Float(0), Float(0), Float(0), 0)
        for y in reach..<max(height - reach, reach) {
            for x in reach..<max(width - reach, reach) {
                // The step to the right and the step down, as far apart as shapes are large.
                for (nextX, nextY) in [(x + reach, y), (x, y + reach)] where nextX < width && nextY < height {
                    guard first[x, y] >= 0, first[nextX, nextY] >= 0, let from = at(x, y), let to = at(nextX, nextY) else { continue }
                    let a = first[nextX, nextY] - first[x, y], b = to - from
                    both += a * b
                    one += a * a
                    two += b * b
                    count += 1
                }
            }
        }
        guard count > 100, one > 0, two > 0 else { return nil }
        return both / (one * two).squareRoot()
    }

    /// Where most is not known, the whole is not.
    private static func halved(_ map: GrayMap) -> GrayMap {
        let result = GrayMap(map.width / 2, map.height / 2), source = map.levels, target = result.levels, width = map.width, wide = result.width
        rows(result.height) { y in
            for x in 0..<wide {
                let i = 2 * y * width + 2 * x, a = source[i], b = source[i + 1], c = source[i + width], d = source[i + width + 1]
                let sum = max(a, 0) + max(b, 0) + max(c, 0) + max(d, 0), known: Float = (a < 0 ? 0 : 1) + (b < 0 ? 0 : 1) + (c < 0 ? 0 : 1) + (d < 0 ? 0 : 1)
                target[y * wide + x] = known < 2 ? -1 : sum / known
            }
        }
        return result
    }

    /// Steps toward the least difference, where what moved between the photos counts little.
    private static func refined(_ start: Move, _ first: GrayMap, _ other: GrayMap, rounds: Int) -> Move? {
        var move = start, spread: Float = 0.1
        let (width, height) = (first.width, first.height), long = Float(max(width, height)), middle = SIMD2(Float(width - 1), Float(height - 1)) / 2
        let levels = first.levels
        for _ in 0..<rounds {
            let now = move, limit = spread
            struct Sums { var matrix = [Double](repeating: 0, count: 16), vector = [Double](repeating: 0, count: 4), size = 0.0, count = 0.0 }
            let parts = Parts<Sums>(height, Sums())
            rows(height) { y in
                guard y > 0, y < height - 1 else { return }
                var m = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0), Float(0), Float(0), Float(0), Float(0)), v = SIMD4<Float>.zero, size: Float = 0, count: Float = 0
                for x in 1..<width - 1 {
                    let level = levels[y * width + x]
                    guard level >= 0 else { continue }
                    let from = SIMD2(Float(x) - middle.x, Float(y) - middle.y) / long, to = now.place(from) * long + middle
                    guard to.x >= 1, to.y >= 1, to.x < Float(width - 2), to.y < Float(height - 2) else { continue }
                    let left = Int(to.x), top = Int(to.y), across = to.x - Float(left), down = to.y - Float(top), place = other.levels + top * width + left
                    let (a, b, c, d) = (place[0], place[1], place[width], place[width + 1])
                    guard min(min(a, b), min(c, d)) >= 0 else { continue }
                    let value = (a + (b - a) * across) * (1 - down) + (c + (d - c) * across) * down
                    let gx = ((b - a) * (1 - down) + (d - c) * down) * long, gy = ((c - a) * (1 - across) + (d - b) * across) * long
                    let miss = value - level, part = miss / limit, weight = 1 / (1 + part * part)
                    let j = SIMD4(gx * from.x + gy * from.y, gy * from.x - gx * from.y, gx, gy), jw = j * weight
                    m.0 += jw.x * j.x; m.1 += jw.x * j.y; m.2 += jw.x * j.z; m.3 += jw.x * j.w; m.4 += jw.y * j.y
                    m.5 += jw.y * j.z; m.6 += jw.y * j.w; m.7 += jw.z * j.z; m.8 += jw.z * j.w; m.9 += jw.w * j.w
                    v += jw * miss
                    size += abs(miss)
                    count += 1
                }
                var sums = Sums()
                sums.matrix = [m.0, m.1, m.2, m.3, m.1, m.4, m.5, m.6, m.2, m.5, m.7, m.8, m.3, m.6, m.8, m.9].map(Double.init)
                (sums.vector, sums.size, sums.count) = ([v.x, v.y, v.z, v.w].map(Double.init), Double(size), Double(count))
                parts[y] = sums
            }
            var all = Sums()
            for y in 0..<height {
                let row = parts[y]
                for i in 0..<16 { all.matrix[i] += row.matrix[i] }
                for i in 0..<4 { all.vector[i] += row.vector[i] }
                all.size += row.size
                all.count += row.count
            }
            guard all.count > max(Double(width * height) / 200, 60), let step = solved(all.matrix, all.vector) else { return nil }
            move.across -= step[0]
            move.down -= step[1]
            move.x -= step[2]
            move.y -= step[3]
            guard move.scale > 0.5, move.scale < 2, move.reach < 1 else { return nil }
            spread = max(Float(all.size / all.count) * 1.5, 0.004)
            if step.map(abs).max()! * Double(long) < 0.01 { break }
        }
        return move
    }

    /// The usual difference between the two, in the middle of the picture where every move has pixels.
    private static func misfit(_ move: Move, _ first: GrayMap, _ other: GrayMap) -> Float? {
        let (width, height) = (first.width, first.height), long = Float(max(width, height)), middle = SIMD2(Float(width - 1), Float(height - 1)) / 2
        let inset = Int(Double(max(width, height)) * 0.04) + 1
        var sum: Float = 0, count: Float = 0
        for y in stride(from: inset, to: height - inset, by: 2) {
            for x in stride(from: inset, to: width - inset, by: 2) where first[x, y] >= 0 {
                let to = move.place(SIMD2(Float(x) - middle.x, Float(y) - middle.y) / long) * long + middle, left = Int(to.x), top = Int(to.y)
                guard to.x >= 0, to.y >= 0, left < width - 1, top < height - 1 else { continue }
                let across = to.x - Float(left), down = to.y - Float(top), (a, b, c, d) = (other[left, top], other[left + 1, top], other[left, top + 1], other[left + 1, top + 1])
                guard min(min(a, b), min(c, d)) >= 0 else { continue }
                sum += min(abs((a + (b - a) * across) * (1 - down) + (c + (d - c) * across) * down - first[x, y]), 0.15)
                count += 1
            }
        }
        return count > 100 ? sum / count : nil
    }

    /// Four equations with four unknowns. Nil if they say too little.
    private static func solved(_ matrix: [Double], _ vector: [Double]) -> [Double]? {
        var rows = (0..<4).map { Array(matrix[$0 * 4..<$0 * 4 + 4]) + [vector[$0]] }
        let most = (0..<4).map { matrix[$0 * 5] }.max() ?? 0
        guard most > 1e-6 else { return nil }
        for i in 0..<4 {
            let best = (i..<4).max { abs(rows[$0][i]) < abs(rows[$1][i]) }!
            rows.swapAt(i, best)
            guard abs(rows[i][i]) > most * 1e-7 else { return nil }
            for other in 0..<4 where other != i {
                let part = rows[other][i] / rows[i][i]
                for column in i..<5 { rows[other][column] -= part * rows[i][column] }
            }
        }
        return (0..<4).map { rows[$0][4] / rows[$0][$0] }
    }
}

/// One result for each row, written from several threads at once.
final class Parts<Value>: @unchecked Sendable {
    private let values: UnsafeMutablePointer<Value>
    private let count: Int

    init(_ count: Int, _ value: Value) {
        self.count = count
        values = .allocate(capacity: count)
        values.initialize(repeating: value, count: count)
    }

    deinit {
        values.deinitialize(count: count)
        values.deallocate()
    }

    subscript(index: Int) -> Value {
        get { values[index] }
        set { values[index] = newValue }
    }
}
