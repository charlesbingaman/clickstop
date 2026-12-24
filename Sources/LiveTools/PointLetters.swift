import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the letters of measuring points go in a chart. Points of about the same color lie almost on top of each other there,
/// and still each letter has to be readable.
public enum PointLetters {
    /// A ring with its dark edge, and a letter, with a little air.
    static let ring = CGSize(width: 12, height: 12), letter = CGSize(width: 9, height: 10)
    /// From the middle of a ring to the middle of its letter. The first is the usual one. Where all are taken, some farther away.
    static let sides: [CGSize] = {
        var all = [CGSize(width: 10.5, height: -6), CGSize(width: -10.5, height: 6), CGSize(width: 10.5, height: 6), CGSize(width: -10.5, height: -6),
                   CGSize(width: 0, height: -12), CGSize(width: 0, height: 12), CGSize(width: 12, height: 0), CGSize(width: -12, height: 0)]
        for reach in [22.0, 30] {
            for step in 0..<12 {
                let turn = Double(step - 1) * Double.pi / 6
                all.append(CGSize(width: reach * cos(turn), height: reach * sin(turn)))
            }
        }
        return all
    }()

    /// Such a letter needs a line to its ring.
    public static func isFar(_ letter: CGPoint, from ring: CGPoint) -> Bool { hypot(letter.x - ring.x, letter.y - ring.y) > 13 }

    /// The middle of each letter: beside its ring, on the first side where nothing else is, or else where the least is covered.
    public static func places(of rings: [CGPoint], in room: CGRect, avoiding others: [CGRect] = []) -> [CGPoint] {
        var taken = rings.map { box($0, ring) } + others
        return rings.map { spot in
            var best = spot, least = CGFloat.infinity
            for side in sides where least > 0 {
                let place = CGPoint(x: spot.x + side.width, y: spot.y + side.height), box = box(place, letter)
                let covered = taken.reduce(0) { $0 + shared(box, $1) }
                // What is cut off cannot be read at all.
                let cost = covered + 10 * (letter.width * letter.height - shared(box, room))
                if cost < least { (best, least) = (place, cost) }
            }
            taken.append(box(best, letter))
            return best
        }
    }

    static func box(_ middle: CGPoint, _ size: CGSize) -> CGRect {
        CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }

    static func shared(_ one: CGRect, _ other: CGRect) -> CGFloat {
        let width = min(one.maxX, other.maxX) - max(one.minX, other.minX), height = min(one.maxY, other.maxY) - max(one.minY, other.minY)
        return max(width, 0) * max(height, 0)
    }
}
