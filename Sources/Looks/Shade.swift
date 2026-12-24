import Foundation

/// A color in sRGB, from 0 to 1.
public struct Shade: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    public init(_ hex: Int) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    public var hex: Int {
        func byte(_ part: Double) -> Int { Int((min(max(part, 0), 1) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }

    public static let black = Shade(0x000000), white = Shade(0xFFFFFF)

    // MARK: Contrast

    /// How much light it gives, as the Web Content Accessibility Guidelines count it.
    public var luminance: Double {
        0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
    }

    /// From 1 for no difference to 21 for black on white.
    public func contrast(with other: Shade) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
    static func curved(_ light: Double) -> Double { light <= 0.0031308 ? 12.92 * light : 1.055 * pow(light, 1 / 2.4) - 0.055 }
}

/// The same color by lightness, strength and hue, in steps that look even to the eye (OKLCH, by Björn Ottosson).
/// Two colors of the same lightness here look equally light, whatever their hue. HSB cannot promise that.
public struct Perceived: Hashable, Sendable {
    /// 0 for black, 1 for white.
    public var lightness: Double
    /// 0 for gray. Strong colors on a display reach about 0.3.
    public var chroma: Double
    /// An angle in radians.
    public var hue: Double

    public init(lightness: Double, chroma: Double, hue: Double) {
        (self.lightness, self.chroma, self.hue) = (lightness, chroma, hue)
    }

    public init(_ shade: Shade) {
        let (r, g, b) = (Shade.linear(shade.red), Shade.linear(shade.green), Shade.linear(shade.blue))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let redGreen = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let blueYellow = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        self.init(lightness: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  redGreen: redGreen, blueYellow: blueYellow)
    }

    private init(lightness: Double, redGreen: Double, blueYellow: Double) {
        self.init(lightness: lightness, chroma: (redGreen * redGreen + blueYellow * blueYellow).squareRoot(), hue: atan2(blueYellow, redGreen))
    }

    /// Part of the way to another color, in a straight line, so that nothing turns through foreign hues.
    public func mixed(with other: Perceived, by part: Double) -> Perceived {
        func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * part }
        return Perceived(lightness: between(lightness, other.lightness),
                         redGreen: between(chroma * cos(hue), other.chroma * cos(other.hue)),
                         blueYellow: between(chroma * sin(hue), other.chroma * sin(other.hue)))
    }

    /// The color on a display. What is too strong for it becomes weaker, but keeps its hue and lightness.
    public var shade: Shade {
        // Room for rounding only: near black even a little more is a color of its own, and black would not be black.
        func isPossible(_ light: (Double, Double, Double)) -> Bool {
            [light.0, light.1, light.2].allSatisfy { $0 >= -0.000001 && $0 <= 1.000001 }
        }
        var chroma = chroma
        if !isPossible(light(chroma)) {
            var (weak, strong) = (0.0, chroma)
            for _ in 0..<20 {
                let middle = (weak + strong) / 2
                if isPossible(light(middle)) { weak = middle } else { strong = middle }
            }
            chroma = weak
        }
        let (r, g, b) = light(chroma)
        func part(_ light: Double) -> Double { min(max(Shade.curved(max(light, 0)), 0), 1) }
        return Shade(red: part(r), green: part(g), blue: part(b))
    }

    private func light(_ chroma: Double) -> (Double, Double, Double) {
        let (a, b) = (chroma * cos(hue), chroma * sin(hue))
        func cube(_ value: Double) -> Double { value * value * value }
        let l = cube(lightness + 0.3963377774 * a + 0.2158037573 * b)
        let m = cube(lightness - 0.1055613458 * a - 0.0638541728 * b)
        let s = cube(lightness - 0.0894841775 * a - 1.2914855480 * b)
        return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }
}
