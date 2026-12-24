import Foundation

/// The assistants that redraw the live view itself.
public struct ImageTools: Codable, Equatable, Sendable {
    public var falseColor = false
    public var highlights = false
    public var peaking = false
    public var mono = false

    public init() {}
}

/// How many pixels have each brightness, from black to white.
public struct Histogram: Equatable, Sendable {
    public static let size = 64
    public var bins = [Int](repeating: 0, count: size)

    public init() {}

    /// Bar heights from 0 to 1. The tallest bar is left out of the scale, so a plain
    /// black or white background does not flatten the rest.
    public var heights: [Double] {
        let second = bins.sorted(by: >).dropFirst().first ?? 0
        guard second > 0 else { return bins.map { $0 > 0 ? 1 : 0 } }
        return bins.map { min(1, Double($0) / Double(second)) }
    }
}

public enum FalseColor {
    /// Each color and the brightness, in percent, below which it applies.
    /// Grays fill the levels in between, so the picture stays readable.
    static let bands: [(below: Int, color: (UInt8, UInt8, UInt8))] = [
        (3, (122, 63, 196)), (12, (47, 111, 214)), (38, (74, 74, 74)), (46, (63, 174, 90)),
        (52, (125, 125, 125)), (62, (229, 154, 181)), (84, (176, 176, 176)), (95, (240, 208, 60)),
        (101, (224, 58, 52)),
    ]

    public static let legend: [(name: String, color: (UInt8, UInt8, UInt8))] = [
        ("Black", bands[0].color), ("Very dark", bands[1].color), ("Middle gray", bands[3].color),
        ("Light skin", bands[5].color), ("Very bright", bands[7].color), ("Nearly white", bands[8].color),
    ]

    static let table: [(UInt8, UInt8, UInt8)] = (0..<256).map { level in
        bands.first { level * 100 < $0.below * 255 }!.color
    }
}

/// The average color of a small part of the picture, from 0 to 255.
public struct Patch: Equatable, Sendable {
    public var red: Double, green: Double, blue: Double
}

public enum LiveImage {
    /// - Parameter place: as fractions of the picture from its top left.
    public static func patch(at place: (x: Double, y: Double), in pixels: UnsafeMutableBufferPointer<UInt8>, width: Int, height: Int) -> Patch {
        let radius = max(2, width / 80)
        let x = min(max(Int(place.x * Double(width)), radius), max(radius, width - radius - 1))
        let y = min(max(Int(place.y * Double(height)), radius), max(radius, height - radius - 1))
        var sum = (0, 0, 0), count = 0
        for row in max(0, y - radius)...min(height - 1, y + radius) {
            for column in max(0, x - radius)...min(width - 1, x + radius) {
                let p = (row * width + column) * 4
                sum = (sum.0 + Int(pixels[p]), sum.1 + Int(pixels[p + 1]), sum.2 + Int(pixels[p + 2]))
                count += 1
            }
        }
        let all = Double(max(1, count))
        return Patch(red: Double(sum.0) / all, green: Double(sum.1) / all, blue: Double(sum.2) / all)
    }

    static let highlightLevel: UInt8 = 243 // 95 percent
    static let edgeStrength = 72

    /// Draws the chosen tools into the picture and measures the original brightness.
    /// Pixels are red, green, blue and one unused byte, without padding between rows.
    public static func apply(_ tools: ImageTools, to pixels: UnsafeMutableBufferPointer<UInt8>,
                             width: Int, height: Int) -> Histogram {
        precondition(width > 0 && height > 0 && pixels.count >= width * height * 4)
        var histogram = Histogram()
        var luma = [UInt8](repeating: 0, count: width * height)
        luma.withUnsafeMutableBufferPointer { luma in
            histogram.bins.withUnsafeMutableBufferPointer { bins in
                for i in 0..<(width * height) {
                    let p = i * 4
                    let y = (Int(pixels[p]) * 54 + Int(pixels[p + 1]) * 183 + Int(pixels[p + 2]) * 19) >> 8
                    luma[i] = UInt8(y)
                    bins[y >> 2] += 1
                }
            }
            guard tools != ImageTools() else { return }
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * width + x, p = i * 4, level = luma[i]
                    var color: (UInt8, UInt8, UInt8)?
                    if tools.falseColor {
                        color = FalseColor.table[Int(level)]
                    } else if tools.mono {
                        color = (level, level, level)
                    }
                    if tools.highlights, level >= highlightLevel, (x + y) % 12 < 6 { color = (255, 64, 51) }
                    if tools.peaking, x > 0, y > 0, x < width - 1, y < height - 1 {
                        let edge = 4 * Int(level) - Int(luma[i - 1]) - Int(luma[i + 1])
                            - Int(luma[i - width]) - Int(luma[i + width])
                        if abs(edge) >= edgeStrength { color = (64, 255, 115) }
                    }
                    if let color { (pixels[p], pixels[p + 1], pixels[p + 2]) = color }
                }
            }
        }
        return histogram
    }
}
