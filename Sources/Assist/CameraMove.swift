import Foundation

/// How the picture lies differently than in the reference: the camera was moved, turned, or stands closer.
public struct CameraMove: Codable, Equatable, Sendable {
    /// Of the picture's content, in parts of the picture's width. Positive is right and down.
    public var x, y: Double
    /// Degrees. Positive is clockwise.
    public var turn: Double
    /// Above 1 is closer.
    public var scale: Double

    public init(x: Double = 0, y: Double = 0, turn: Double = 0, scale: Double = 1) {
        (self.x, self.y, self.turn, self.scale) = (x, y, turn, scale)
    }

    /// How far the content has moved at most, in parts of the width. A corner feels a turn and a change of scale the most.
    public var size: Double {
        hypot(x, y) + 0.6 * (abs(turn) * .pi / 180 + abs(scale - 1))
    }

    /// Where a point of the reference is in the photo, in pixels.
    @inline(__always) func place(_ px: Float, _ py: Float, _ map: Map) -> (Float, Float) {
        let (dx, dy) = (px - map.middleX, py - map.middleY)
        return (map.middleX + map.a * dx - map.b * dy + map.x, map.middleY + map.b * dx + map.a * dy + map.y)
    }

    /// The same as numbers for one size of picture.
    struct Map {
        var a: Float, b: Float, x: Float, y: Float
        let middleX, middleY: Float
    }

    func map(width: Int, height: Int) -> Map {
        let angle = turn * .pi / 180
        return Map(a: Float(scale * cos(angle)), b: Float(scale * sin(angle)), x: Float(x * Double(width)), y: Float(y * Double(width)),
                   middleX: Float(width - 1) / 2, middleY: Float(height - 1) / 2)
    }

    init(_ map: Map, width: Int) {
        self.init(x: Double(map.x) / Double(width), y: Double(map.y) / Double(width), turn: Double(atan2(map.b, map.a)) * 180 / .pi,
                  scale: Double(hypot(map.a, map.b)))
    }

    // MARK: Finding it

    /// Finds the move that lays two pictures of the same size over each other. What has changed between them counts little,
    /// and brightness does not count at all.
    static func between(_ reference: Layer, _ photo: Layer) -> CameraMove {
        var sizes = [(reference, photo)]
        while max(sizes.last!.0.width, sizes.last!.0.height) > 120 { sizes.append((sizes.last!.0.halved(), sizes.last!.1.halved())) }
        let smallest = sizes.removeLast()
        let shapes = (smallest.0.shapes(6), smallest.1.shapes(6))
        var move = coarse(shapes.0, shapes.1)
        move = refined(move, shapes.0, shapes.1)
        for (a, b) in sizes.reversed() { move = refined(move, a.shapes(8), b.shapes(8)) }
        return move
    }

    /// Tries every shift up to an eighth of the picture.
    private static func coarse(_ a: Layer, _ b: Layer) -> CameraMove {
        let reach = max(a.width, a.height) / 8
        var best = (score: -Float.infinity, x: 0, y: 0)
        a.values.withUnsafeBufferPointer { from in
            b.values.withUnsafeBufferPointer { to in
                for dy in -reach...reach {
                    for dx in -reach...reach {
                        var sum: Float = 0, count: Float = 0
                        for y in stride(from: max(0, -dy), to: min(a.height, a.height - dy), by: 2) {
                            for x in stride(from: max(0, -dx), to: min(a.width, a.width - dx), by: 2) {
                                sum += min(max(from[y * a.width + x], -2), 2) * min(max(to[(y + dy) * a.width + x + dx], -2), 2)
                                count += 1
                            }
                        }
                        // Between equals the smaller move wins.
                        let score = sum / max(count, 1) - 0.0002 * Float(abs(dx) + abs(dy))
                        if score > best.score { best = (score, dx, dy) }
                    }
                }
            }
        }
        return CameraMove(x: Double(best.x) / Double(a.width), y: Double(best.y) / Double(a.width))
    }

    /// Follows the slopes of the picture to the best fit, a few steps.
    private static func refined(_ start: CameraMove, _ a: Layer, _ b: Layer) -> CameraMove {
        var map = start.map(width: a.width, height: a.height)
        // Long edges only, so that every size takes about as long.
        let step = max(1, max(a.width, a.height) / 400)
        for _ in 0..<12 {
            var normal = [Double](repeating: 0, count: 16), right = [Double](repeating: 0, count: 4)
            for y in stride(from: 2, to: a.height - 2, by: step) {
                for x in stride(from: 2, to: a.width - 2, by: step) {
                    let i = y * a.width + x
                    let (sx, sy) = (a.values[i + 1] - a.values[i - 1], a.values[i + a.width] - a.values[i - a.width])
                    guard abs(sx) + abs(sy) > 0.15 else { continue }
                    let (dx, dy) = (Float(x) - map.middleX, Float(y) - map.middleY)
                    let (px, py) = (map.middleX + map.a * dx - map.b * dy + map.x, map.middleY + map.b * dx + map.a * dy + map.y)
                    guard let value = b.value(px, py) else { continue }
                    let gap = value - a.values[i]
                    // Anything that differs a lot is another thing, not a small shift.
                    let trust = 1 / (1 + (gap / 0.5) * (gap / 0.5))
                    let weight = Double(trust * trust)
                    let (gx, gy) = (Double(sx) / 2, Double(sy) / 2)
                    let slopes = [gx * Double(dx) + gy * Double(dy), -gx * Double(dy) + gy * Double(dx), gx, gy]
                    for r in 0..<4 {
                        right[r] -= weight * slopes[r] * Double(gap)
                        for c in 0..<4 { normal[r * 4 + c] += weight * slopes[r] * slopes[c] }
                    }
                }
            }
            guard let change = Equations.solve(normal, right) else { break }
            map.a += Float(change[0]); map.b += Float(change[1]); map.x += Float(change[2]); map.y += Float(change[3])
            if abs(change[2]) + abs(change[3]) < 0.003, abs(change[0]) + abs(change[1]) < 0.00002 { break }
        }
        let found = CameraMove(map, width: a.width)
        // Two pictures that have nothing in common can send it anywhere.
        guard abs(found.scale - 1) < 0.25, abs(found.turn) < 15, hypot(found.x, found.y) < 0.3 else { return start }
        return found
    }
}
