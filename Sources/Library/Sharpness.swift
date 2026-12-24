import Foundation

/// A small gray picture to measure.
public struct GrayPicture: Sendable {
    public let width, height: Int
    public let levels: [UInt8]

    public init(width: Int, height: Int, levels: [UInt8]) {
        precondition(levels.count == width * height)
        (self.width, self.height, self.levels) = (width, height, levels)
    }

    private static let tile = 32

    /// How crisp the crispest tenth of an area is. Only the best tiles count, because a sharp portrait
    /// has a smooth cheek and a smooth background.
    public func sharpness(in area: PhotoFacts.Area? = nil) -> Double {
        guard let frame = frame(area), frame.right - frame.left > 4, frame.bottom - frame.top > 4 else { return 0 }
        var scores: [Double] = []
        for top in stride(from: frame.top, to: frame.bottom, by: Self.tile) {
            for left in stride(from: frame.left, to: frame.right, by: Self.tile) {
                let (right, bottom) = (min(left + Self.tile, frame.right), min(top + Self.tile, frame.bottom))
                // A narrow rest of a tile would jump at the smallest detail.
                guard right - left >= Self.tile / 2 || frame.right - frame.left < Self.tile,
                      bottom - top >= Self.tile / 2 || frame.bottom - frame.top < Self.tile else { continue }
                scores.append(detail(left, top, right, bottom))
            }
        }
        scores.sort(by: >)
        let best = scores.prefix(max(1, scores.count / 10))
        return best.isEmpty ? 0 : best.reduce(0, +) / Double(best.count)
    }

    /// The spread of the brightness steps between neighbors, less in tiles with little contrast,
    /// where the steps are only noise.
    private func detail(_ left: Int, _ top: Int, _ right: Int, _ bottom: Int) -> Double {
        var sum = 0, squares = 0, count = 0, low = 255, high = 0
        levels.withUnsafeBufferPointer { levels in
            for y in max(1, top)..<min(height - 1, bottom) {
                for x in max(1, left)..<min(width - 1, right) {
                    let i = y * width + x, level = Int(levels[i])
                    let edge = 4 * level - Int(levels[i - 1]) - Int(levels[i + 1]) - Int(levels[i - width]) - Int(levels[i + width])
                    sum += edge
                    squares += edge * edge
                    count += 1
                    low = min(low, level)
                    high = max(high, level)
                }
            }
        }
        guard count > 0 else { return 0 }
        let mean = Double(sum) / Double(count)
        let spread = (Double(squares) / Double(count) - mean * mean).squareRoot()
        // Measured against the contrast, so that a dim photo is not called soft.
        return high - low < 12 ? 0 : 100 * spread / Double(high - low + 40)
    }

    /// The part of an area that is white, from 0 to 1.
    public func burnt(in area: PhotoFacts.Area? = nil) -> Double {
        guard let frame = frame(area) else { return 0 }
        var white = 0
        for y in frame.top..<frame.bottom {
            for x in frame.left..<frame.right where levels[y * width + x] >= 252 { white += 1 }
        }
        return Double(white) / Double((frame.right - frame.left) * (frame.bottom - frame.top))
    }

    private func frame(_ area: PhotoFacts.Area?) -> (left: Int, top: Int, right: Int, bottom: Int)? {
        guard let area else { return width > 0 && height > 0 ? (0, 0, width, height) : nil }
        func place(_ part: Double, _ size: Int) -> Int { min(max(Int((part * Double(size)).rounded()), 0), size) }
        let frame = (place(area.x, width), place(area.y, height), place(area.x + area.width, width), place(area.y + area.height, height))
        return frame.2 > frame.0 && frame.3 > frame.1 ? frame : nil
    }
}
