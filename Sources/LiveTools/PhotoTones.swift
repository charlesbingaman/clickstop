import Dispatch
import Foundation

/// A photo unpacked in memory, in one of the two forms that the Mac opens photos in. It must stay in place while this is used.
public struct PhotoPixels: @unchecked Sendable {
    /// Brightness for each pixel, and color once for every two by two, as a JPEG keeps it.
    struct Planes {
        let luma: UnsafePointer<UInt8>, lumaRow: Int
        let color: UnsafePointer<UInt8>, colorRow: Int
    }

    enum Form {
        case planes(Planes)
        /// Blue, green, red and one unused byte.
        case whole(UnsafePointer<UInt8>, row: Int)
    }

    public let width: Int, height: Int
    let form: Form

    /// Full range, as in every JPEG. Blue comes before red in the color plane.
    public init(luma: UnsafePointer<UInt8>, lumaRow: Int, color: UnsafePointer<UInt8>, colorRow: Int, width: Int, height: Int) {
        (self.width, self.height) = (width, height)
        form = .planes(Planes(luma: luma, lumaRow: lumaRow, color: color, colorRow: colorRow))
    }

    public init(bgra: UnsafePointer<UInt8>, row: Int, width: Int, height: Int) {
        (self.width, self.height) = (width, height)
        form = .whole(bgra, row: row)
    }

    /// What red, green and blue differ from the brightness, by the rules of a JPEG.
    @inline(__always) static func offsets(_ blue: UInt8, _ red: UInt8) -> (red: Int, green: Int, blue: Int) {
        let (b, r) = (Int(blue) - 128, Int(red) - 128)
        return ((359 * r + 128) >> 8, -((88 * b + 183 * r + 128) >> 8), (454 * b + 128) >> 8)
    }

    @inline(__always) static func limited(_ value: Int) -> Int { min(max(value, 0), 255) }

    /// From 0 to 255.
    func color(x: Int, y: Int) -> (red: Int, green: Int, blue: Int) {
        switch form {
        case .planes(let planes):
            let level = Int(planes.luma[y * planes.lumaRow + x]), place = y / 2 * planes.colorRow + x / 2 * 2
            let off = Self.offsets(planes.color[place], planes.color[place + 1])
            return (Self.limited(level + off.red), Self.limited(level + off.green), Self.limited(level + off.blue))
        case .whole(let bytes, let row):
            let place = y * row + x * 4
            return (Int(bytes[place + 2]), Int(bytes[place + 1]), Int(bytes[place]))
        }
    }

    /// The average of five by five pixels, so that noise does not make the numbers jump.
    /// - Parameter place: as fractions of the picture from its top left.
    public func patch(at place: (x: Double, y: Double)) -> Patch {
        func range(_ part: Double, _ length: Int) -> ClosedRange<Int> {
            let middle = min(max(Int(part * Double(length)), 0), length - 1)
            return max(0, middle - 2)...min(length - 1, middle + 2)
        }
        let columns = range(place.x, width), rows = range(place.y, height)
        var sum = (0, 0, 0)
        for y in rows {
            for x in columns {
                let color = color(x: x, y: y)
                sum = (sum.0 + color.red, sum.1 + color.green, sum.2 + color.blue)
            }
        }
        let all = Double(columns.count * rows.count)
        return Patch(red: Double(sum.0) / all, green: Double(sum.1) / all, blue: Double(sum.2) / all)
    }

    /// Runs the work on bands of rows at the same time. Each band starts on an even row.
    fileprivate func inBands<Result: Sendable>(_ work: @Sendable (Range<Int>) -> Result) -> [Result] {
        let count = max(1, min(8, height / 64)), step = (height / count + 1) / 2 * 2
        let results = Results<Result>(count)
        DispatchQueue.concurrentPerform(iterations: count) { band in
            let start = min(band * step, height)
            results.set(band, work(start..<(band == count - 1 ? height : min(start + step, height))))
        }
        return results.all
    }

    private final class Results<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Value?]
        init(_ count: Int) { values = Array(repeating: nil, count: count) }
        func set(_ index: Int, _ value: Value) { lock.withLock { values[index] = value } }
        var all: [Value] { values.compactMap { $0 } }
    }
}

/// From where on a photo counts as blown or blocked, in percent of full brightness.
public struct ToneLimits: Codable, Equatable, Sendable {
    /// 98 percent is 250 of 255, where Capture One starts too.
    public var highlights = 98.0
    public var shadows = 2.0

    public static let highlightRange = 60.0...100, shadowRange = 0.0...30

    public init(highlights: Double = 98, shadows: Double = 2) { (self.highlights, self.shadows) = (highlights, shadows) }

    /// The first level that is marked, from 0 to 255.
    var highlightLevel: Int { Int((min(max(highlights, 0), 100) * 2.55).rounded(.up)) }
    /// The last level that is marked.
    var shadowLevel: Int { Int(min(max(shadows, 0), 100) * 2.55) }
}

/// How the levels of a photo are spread, from black to white.
public struct PhotoTones: Equatable, Sendable {
    /// How many pixels have each level. One pixel in four is counted for these, which looks the same.
    public private(set) var brightness = [Int](repeating: 0, count: 256)
    public private(set) var red = [Int](repeating: 0, count: 256)
    public private(set) var green = [Int](repeating: 0, count: 256)
    public private(set) var blue = [Int](repeating: 0, count: 256)
    /// The strongest of the three colors of every pixel. It tells how much is blown or blocked, for any limit.
    private var strongest = [Int](repeating: 0, count: 256)

    public init(of pixels: PhotoPixels) {
        let parts = pixels.inBands { rows in
            var counts = [Int](repeating: 0, count: 256 * 5)
            counts.withUnsafeMutableBufferPointer { counts in Self.count(pixels, rows, counts) }
            return counts
        }
        var all = [Int](repeating: 0, count: 256 * 5)
        for part in parts { for index in all.indices { all[index] += part[index] } }
        func list(_ index: Int) -> [Int] { Array(all[index * 256..<(index + 1) * 256]) }
        (brightness, red, green, blue, strongest) = (list(0), list(1), list(2), list(3), list(4))
    }

    private static func count(_ pixels: PhotoPixels, _ rows: Range<Int>, _ counts: UnsafeMutableBufferPointer<Int>) {
        @inline(__always) func note(_ r: Int, _ g: Int, _ b: Int) {
            counts[(r * 54 + g * 183 + b * 19) >> 8] += 1
            counts[256 + r] += 1
            counts[512 + g] += 1
            counts[768 + b] += 1
        }
        let width = pixels.width
        switch pixels.form {
        case .planes(let planes):
            for y in rows {
                let luma = planes.luma + y * planes.lumaRow, color = planes.color + y / 2 * planes.colorRow
                var x = 0
                while x < width {
                    let off = PhotoPixels.offsets(color[x], color[x + 1]), most = max(off.red, off.green, off.blue)
                    let level = Int(luma[x])
                    counts[1024 + PhotoPixels.limited(level + most)] += 1
                    if x + 1 < width { counts[1024 + PhotoPixels.limited(Int(luma[x + 1]) + most)] += 1 }
                    if y % 2 == 0 {
                        note(PhotoPixels.limited(level + off.red), PhotoPixels.limited(level + off.green), PhotoPixels.limited(level + off.blue))
                    }
                    x += 2
                }
            }
        case .whole(let bytes, let row):
            for y in rows {
                var place = bytes + y * row
                for x in 0..<width {
                    let (b, g, r) = (Int(place[0]), Int(place[1]), Int(place[2]))
                    counts[1024 + max(r, g, b)] += 1
                    if y % 2 == 0, x % 2 == 0 { note(r, g, b) }
                    place += 4
                }
            }
        }
    }

    // MARK: Blown and blocked

    private var count: Int { max(1, strongest.reduce(0, +)) }

    /// The part of the photo, from 0 to 1, where at least one color is at the limit or above, so that detail is lost there.
    public func blown(at limits: ToneLimits) -> Double { Double(strongest[limits.highlightLevel...].reduce(0, +)) / Double(count) }

    /// The part where all three colors are at the limit or below.
    public func blocked(at limits: ToneLimits) -> Double { Double(strongest[...limits.shadowLevel].reduce(0, +)) / Double(count) }

    /// "0%" only if there is nothing at all, because a few pixels are painted too.
    public static func text(_ part: Double) -> String {
        let percent = part * 100
        if percent <= 0 { return "0%" }
        if percent < 0.1 { return "<0.1%" }
        let tenths = Int((percent * 10).rounded())
        return percent < 10 && tenths % 10 != 0 ? "\(tenths / 10).\(tenths % 10)%" : "\(Int(percent.rounded()))%"
    }

    // MARK: Drawing

    /// Heights from 0 to 1 for a histogram, all four on one scale so that they can be compared.
    /// A plain white or black background would flatten everything else, so the two ends do not count for the scale.
    public func heights(_ columns: Int = 128) -> (brightness: [Double], red: [Double], green: [Double], blue: [Double]) {
        let lists = [brightness, red, green, blue].map { list -> [Double] in
            let size = 256 / columns
            return (0..<columns).map { Double(list[$0 * size..<($0 + 1) * size].reduce(0, +)) }
        }
        let inside = lists.map { $0.dropFirst().dropLast().max() ?? 0 }.max() ?? 0
        let most = inside > 0 ? inside : lists.compactMap { $0.max() }.max() ?? 1
        let scaled = lists.map { $0.map { min(1, $0 / max(most, 1)) } }
        return (scaled[0], scaled[1], scaled[2], scaled[3])
    }
}

/// Colors for the parts of a photo that are blown or blocked, to lay over it.
public enum TonePaint {
    /// One pixel stands for two by two of the photo, and is painted if any of the four has to be. So not even a speck goes missing.
    public static func size(for pixels: PhotoPixels) -> (width: Int, height: Int) { ((pixels.width + 1) / 2, (pixels.height + 1) / 2) }

    public static let highlightColor = 0xFF4033, shadowColor = 0x3C78FF

    /// - Parameter target: blue, green, red and opacity for each pixel, in rows of `row` pixels. Every pixel is written.
    public static func paint(_ pixels: PhotoPixels, _ limits: ToneLimits, highlights: Bool, shadows: Bool,
                             into target: UnsafeMutablePointer<UInt32>, row: Int) {
        // Levels that nothing reaches leave a side out.
        let high = highlights ? limits.highlightLevel : 256, low = shadows ? limits.shadowLevel : -1
        let red = UInt32(0xFF00_0000) | UInt32(highlightColor), blue = UInt32(0xFF00_0000) | UInt32(shadowColor)
        let output = Output(start: target)
        let (width, height) = (pixels.width, pixels.height)
        _ = pixels.inBands { rows in
            @inline(__always) func color(_ least: Int, _ most: Int) -> UInt32 { most >= high ? red : least <= low ? blue : 0 }
            for y in stride(from: rows.lowerBound, to: rows.upperBound, by: 2) {
                let line = output.start + y / 2 * row, below = min(y + 1, height - 1)
                switch pixels.form {
                case .planes(let planes):
                    let top = planes.luma + y * planes.lumaRow, bottom = planes.luma + below * planes.lumaRow
                    let colors = planes.color + y / 2 * planes.colorRow
                    for x in stride(from: 0, to: width, by: 2) {
                        let off = PhotoPixels.offsets(colors[x], colors[x + 1]), most = max(off.red, off.green, off.blue), next = min(x + 1, width - 1)
                        let (a, b, c, d) = (top[x], top[next], bottom[x], bottom[next])
                        line[x / 2] = color(PhotoPixels.limited(Int(min(a, b, c, d)) + most), PhotoPixels.limited(Int(max(a, b, c, d)) + most))
                    }
                case .whole(let bytes, let bytesRow):
                    @inline(__always) func strongest(_ x: Int, _ y: Int) -> Int {
                        let place = bytes + y * bytesRow + x * 4
                        return Int(max(place[0], place[1], place[2]))
                    }
                    for x in stride(from: 0, to: width, by: 2) {
                        let next = min(x + 1, width - 1)
                        let (a, b, c, d) = (strongest(x, y), strongest(next, y), strongest(x, below), strongest(next, below))
                        line[x / 2] = color(min(a, b, c, d), max(a, b, c, d))
                    }
                }
            }
        }
    }

    private struct Output: @unchecked Sendable { let start: UnsafeMutablePointer<UInt32> }
}

extension Patch {
    /// Hue in degrees, saturation and brightness in percent.
    public var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let most = max(red, green, blue), least = min(red, green, blue), range = most - least
        guard range > 0 else { return (0, 0, most / 2.55) }
        let turn = most == red ? (green - blue) / range : most == green ? 2 + (blue - red) / range : 4 + (red - green) / range
        return ((turn * 60 + 360).truncatingRemainder(dividingBy: 360), range / most * 100, most / 2.55)
    }
}
