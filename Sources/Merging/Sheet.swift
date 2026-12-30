import Dispatch
import Foundation

/// A picture in memory: red, green and blue from 0 to 1 as in its file, and in the last place how much each pixel counts.
/// It is handed on and not copied, as each takes 16 bytes a pixel.
public final class Sheet: @unchecked Sendable {
    public typealias Pixel = SIMD4<Float>

    public let width, height: Int
    let pixels: UnsafeMutablePointer<Pixel>
    var count: Int { width * height }

    init(_ width: Int, _ height: Int) {
        (self.width, self.height) = (width, height)
        pixels = .allocate(capacity: max(width * height, 1))
        pixels.initialize(repeating: .zero, count: max(width * height, 1))
    }

    deinit { pixels.deallocate() }

    /// - Parameter bytes: four for each pixel. The one that is neither of the three colors is not read.
    public convenience init(_ bytes: UnsafeRawPointer, width: Int, height: Int, rowBytes: Int, isBlueFirst: Bool) {
        self.init(width, height)
        let pixels = pixels, (red, blue) = isBlueFirst ? (2, 0) : (0, 2)
        let bytes = bytes.assumingMemoryBound(to: UInt8.self)
        rows(height) { y in
            var source = bytes + y * rowBytes, target = pixels + y * width
            for _ in 0..<width {
                target.pointee = Pixel(Float(source[red]), Float(source[1]), Float(source[blue]), 255) / 255
                source += 4
                target += 1
            }
        }
    }

    /// Writes it as whole numbers, with 255 in the fourth place.
    public func write(to bytes: UnsafeMutableRawPointer, rowBytes: Int, isBlueFirst: Bool) {
        let (pixels, width) = (pixels, width), (red, blue) = isBlueFirst ? (2, 0) : (0, 2)
        let bytes = bytes.assumingMemoryBound(to: UInt8.self)
        rows(height) { y in
            var source = pixels + y * width, target = bytes + y * rowBytes
            for _ in 0..<width {
                let color = (source.pointee * 255 + 0.5).clamped(lowerBound: .zero, upperBound: Pixel(repeating: 255))
                (target[red], target[1], target[blue], target[3]) = (UInt8(color.x), UInt8(color.y), UInt8(color.z), 255)
                source += 1
                target += 4
            }
        }
    }

    /// Between pixels it is mixed from the four around. Nil outside of the picture.
    @inline(__always) func value(x: Float, y: Float) -> Pixel? {
        guard x >= 0, y >= 0, x <= Float(width - 1), y <= Float(height - 1) else { return nil }
        let left = min(Int(x), width - 2), top = min(Int(y), height - 2), across = x - Float(left), down = y - Float(top)
        let place = pixels + top * width + left
        let above = place[0] + (place[1] - place[0]) * across, below = place[width] + (place[width + 1] - place[width]) * across
        return above + (below - above) * down
    }

    /// Mixed from the sixteen around (Catmull and Rom), which keeps fine detail as sharp as it was. Four would soften it by up to a third, and it is all about sharpness here.
    @inline(__always) func sharpValue(x: Float, y: Float) -> Pixel? {
        let left = Int(x), top = Int(y)
        guard x >= 1, y >= 1, left < width - 2, top < height - 2 else { return value(x: x, y: y) }
        @inline(__always) func parts(_ t: Float) -> SIMD4<Float> {
            let t2 = t * t, t3 = t2 * t
            return SIMD4(-t + 2 * t2 - t3, 2 - 5 * t2 + 3 * t3, t + 4 * t2 - 3 * t3, t3 - t2) * 0.5
        }
        let across = parts(x - Float(left)), down = parts(y - Float(top))
        var sum = Pixel.zero, least = Pixel.one, most = Pixel.zero
        for row in 0..<4 {
            let place = pixels + (top + row - 1) * width + left, (a, b, c, d) = (place[-1], place[0], place[1], place[2])
            var line = a * across.x
            line += b * across.y
            line += c * across.z
            line += d * across.w
            // The library's own pointwiseMin takes far longer.
            least.replace(with: a, where: a .< least); most.replace(with: a, where: a .> most)
            least.replace(with: b, where: b .< least); most.replace(with: b, where: b .> most)
            least.replace(with: c, where: c .< least); most.replace(with: c, where: c .> most)
            least.replace(with: d, where: d .< least); most.replace(with: d, where: d .> most)
            sum += line * down[row]
        }
        // Beside an edge the sum goes too far, and light gray would count as white.
        return sum.clamped(lowerBound: least, upperBound: most)
    }

    /// As it would look from where the first photo was taken. Pixels that this one does not have count nothing.
    func moved(_ move: Move) -> Sheet {
        // Less than a twentieth of a pixel is nothing but a guess, as with a tripod.
        guard move.reach * Double(max(width, height)) > 0.05 else { return self }
        let result = Sheet(width, height), pixels = result.pixels, width = width
        let long = Float(max(width, height)), middle = SIMD2(Float(width - 1), Float(height - 1)) / 2
        let step = SIMD2(Float(move.across), Float(move.down))
        rows(height) { y in
            var place = move.place(SIMD2(-middle.x, Float(y) - middle.y) / long) * long + middle
            for x in 0..<width {
                if let value = sharpValue(x: place.x, y: place.y) { pixels[y * width + x] = value }
                place += step
            }
        }
        return result
    }

    // MARK: Smaller and larger

    /// Half as wide and high, without shimmer.
    func halved() -> Sheet {
        let wide = (width + 1) / 2, high = (height + 1) / 2, (width, height) = (width, height)
        let between = Sheet(wide, height), result = Sheet(wide, high)
        let source = pixels, middle = between.pixels, target = result.pixels
        rows(height) { y in
            let row = source + y * width, out = middle + y * wide
            for x in 0..<wide {
                let at = 2 * x, l1 = max(at - 1, 0), l2 = max(at - 2, 0), r1 = min(at + 1, width - 1), r2 = min(at + 2, width - 1)
                let near = row[l1] + row[r1], far = row[l2] + row[r2]
                out[x] = row[at] * 0.375 + near * 0.25 + far * 0.0625
            }
        }
        rows(high) { y in
            let at = 2 * y, out = target + y * wide
            let a = middle + max(at - 2, 0) * wide, b = middle + max(at - 1, 0) * wide, c = middle + at * wide
            let d = middle + min(at + 1, height - 1) * wide, e = middle + min(at + 2, height - 1) * wide
            for x in 0..<wide {
                let near = b[x] + d[x], far = a[x] + e[x]
                out[x] = c[x] * 0.375 + near * 0.25 + far * 0.0625
            }
        }
        return result
    }

    /// Twice as large, smooth between the pixels.
    func doubled(_ wide: Int, _ high: Int) -> Sheet {
        let (width, height) = (width, height)
        let between = Sheet(wide, height), result = Sheet(wide, high)
        let source = pixels, middle = between.pixels, target = result.pixels
        rows(height) { y in
            let row = source + y * width, out = middle + y * wide
            for x in 0..<wide {
                let at = x / 2, right = min(at + 1, width - 1)
                out[x] = x & 1 == 1 ? (row[at] + row[right]) * 0.5 : row[at] * 0.75 + (row[max(at - 1, 0)] + row[right]) * 0.125
            }
        }
        rows(high) { y in
            let at = y / 2, out = target + y * wide, here = middle + at * wide, below = middle + min(at + 1, height - 1) * wide, above = middle + max(at - 1, 0) * wide
            if y & 1 == 1 { for x in 0..<wide { out[x] = (here[x] + below[x]) * 0.5 } } else {
                for x in 0..<wide {
                    let sides = above[x] + below[x]
                    out[x] = here[x] * 0.75 + sides * 0.125
                }
            }
        }
        return result
    }

    var gray: GrayMap {
        let result = GrayMap(width, height), pixels = pixels, levels = result.levels, width = width
        rows(height) { y in for i in y * width..<(y + 1) * width { levels[i] = pixels[i].brightness } }
        return result
    }
}

extension SIMD4<Float> {
    /// Of the first three, for the eye.
    @inline(__always) var brightness: Float { 0.299 * x + 0.587 * y + 0.114 * z }
}

/// One number for each pixel.
final class GrayMap: @unchecked Sendable {
    let width, height: Int
    let levels: UnsafeMutablePointer<Float>
    var count: Int { width * height }

    init(_ width: Int, _ height: Int, _ value: Float = 0) {
        (self.width, self.height) = (width, height)
        levels = .allocate(capacity: max(width * height, 1))
        levels.initialize(repeating: value, count: max(width * height, 1))
    }

    deinit { levels.deallocate() }

    subscript(x: Int, y: Int) -> Float { levels[y * width + x] }

    /// Each is the mean of four.
    func halved() -> GrayMap {
        let result = GrayMap(max(width / 2, 1), max(height / 2, 1)), source = levels, target = result.levels, width = width, wide = result.width
        guard width > 1, height > 1 else { return self }
        rows(result.height) { y in
            for x in 0..<wide {
                let i = 2 * y * width + 2 * x
                target[y * wide + x] = (source[i] + source[i + 1] + source[i + width] + source[i + width + 1]) / 4
            }
        }
        return result
    }

    /// Halved until its long side is no longer than this.
    func shrunk(to pixels: Int) -> GrayMap {
        var map = self
        while max(map.width, map.height) > pixels, min(map.width, map.height) > 1 { map = map.halved() }
        return map
    }

    /// The mean of what is around, up to so many pixels away.
    func blurred(_ reach: Int) -> GrayMap {
        let across = GrayMap(width, height), result = GrayMap(width, height)
        let source = levels, middle = across.levels, target = result.levels, (width, height) = (width, height), part = 1 / Float(2 * reach + 1)
        rows(height) { y in
            let row = source + y * width, out = middle + y * width
            var sum: Float = 0
            for x in -reach...reach { sum += row[min(max(x, 0), width - 1)] }
            for x in 0..<width {
                out[x] = sum * part
                sum += row[min(x + reach + 1, width - 1)] - row[max(x - reach, 0)]
            }
        }
        rows(height) { y in
            let out = target + y * width
            for x in 0..<width { out[x] = 0 }
            for other in y - reach...y + reach {
                let row = middle + min(max(other, 0), height - 1) * width
                for x in 0..<width { out[x] += row[x] }
            }
            for x in 0..<width { out[x] *= part }
        }
        return result
    }
}

/// Goes through all rows on all cores. Each row is written by one of them only, which the compiler cannot know.
func rows(_ count: Int, _ body: (Int) -> Void) {
    struct Work: @unchecked Sendable { let body: (Int) -> Void }
    let size = max(count / 32, 1), parts = (count + size - 1) / size
    withoutActuallyEscaping(body) { body in
        let work = Work(body: body)
        DispatchQueue.concurrentPerform(iterations: parts) { part in
            for row in part * size..<min((part + 1) * size, count) { work.body(row) }
        }
    }
}
