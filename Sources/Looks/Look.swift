import Foundation
import Words

/// How the app looks: what a person can choose in Settings > Appearance. `Tones` works out every color from it.
public struct Look: Codable, Equatable, Sendable {
    public enum Appearance: String, Codable, CaseIterable, Sendable {
        /// As the Mac.
        case auto = "Auto"
        case light = "Light"
        case dark = "Dark"
        /// A black background, for displays whose black gives no light.
        case black = "Black"
    }

    /// The color of the background. Everything that lies on it takes on the same hue.
    public enum Tint: Codable, Hashable, Sendable {
        /// The standard, from the design system.
        case graphite
        case neutral, midnight, forest, umber, plum
        /// Only its hue and strength count. How light a background is follows from the appearance, or text on it could not be read.
        case own(Shade)

        /// Those with a name.
        public static let all: [Tint] = [.graphite, .neutral, .midnight, .forest, .umber, .plum]
    }

    /// What is around a photo.
    public enum Surround: Codable, Hashable, Sendable {
        /// The same as the toolbar, or as the background of the window.
        case toolbar, background
        case white, lightGray, middleGray, darkGray, black
        case own(Shade)

        public static let all: [Surround] = [.toolbar, .background, .white, .lightGray, .middleGray, .darkGray, .black]
    }

    /// The controls that float over a photo.
    public enum Glass: String, Codable, CaseIterable, Sendable { case clear = "Clear", standard = "Standard", tinted = "Tinted", solid = "Solid" }

    /// A part of the app with a background of its own.
    public enum Place: String, CaseIterable, Sendable {
        case shooting = "Live Shooting", photo = "Large Photo", library = "Library"
    }

    public var appearance = Appearance.auto
    /// Whether the dark half of Auto is black.
    public var darkIsBlack = false
    public var tint = Tint.graphite
    public var surround = Surround.toolbar

    /// Whether each place has a background of its own. The choices below wait until then.
    public var isPerPlace = false
    public var libraryTint = Tint.graphite
    public var liveSurround = Surround.toolbar

    /// From the standard, 0, to the values for the Mac's Increase Contrast, 1.
    public var contrast = 0.0
    /// How strong the tint is: 0 for gray, 1 for the standard.
    public var strength = 1.0
    public static let strongest = 3.0
    public var glass = Glass.standard

    public init() {}

    /// What was saved by another version keeps what this one knows.
    public init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ standard: Value) -> Value {
            (try? saved.decodeIfPresent(Value.self, forKey: key)) ?? standard
        }
        appearance = read(.appearance, appearance)
        darkIsBlack = read(.darkIsBlack, darkIsBlack)
        tint = read(.tint, tint)
        surround = read(.surround, surround)
        isPerPlace = read(.isPerPlace, isPerPlace)
        libraryTint = read(.libraryTint, libraryTint)
        liveSurround = read(.liveSurround, liveSurround)
        contrast = min(max(read(.contrast, contrast), 0), 1)
        strength = min(max(read(.strength, strength), 0), Self.strongest)
        glass = read(.glass, glass)
    }

    // MARK: By place

    public subscript(tintOf place: Place) -> Tint {
        get { isPerPlace && place == .library ? libraryTint : tint }
        set { if isPerPlace, place == .library { libraryTint = newValue } else { tint = newValue } }
    }

    public subscript(surroundOf place: Place) -> Surround {
        get { isPerPlace && place == .shooting ? liveSurround : surround }
        set { if isPerPlace, place == .shooting { liveSurround = newValue } else { surround = newValue } }
    }

    /// Starts from what is on screen, so that nothing jumps when the switch is turned on for the first time.
    public mutating func choosePerPlace(_ isOn: Bool) {
        if isOn, !isPerPlace { (libraryTint, liveSurround) = (tint, surround) }
        isPerPlace = isOn
    }
}

extension Look.Tint {
    public var name: String {
        switch self {
        case .graphite: loc("Graphite")
        case .neutral: loc("Neutral")
        case .midnight: loc("Midnight")
        case .forest: loc("Forest")
        case .umber: loc("Umber")
        case .plum: loc("Plum")
        case .own: loc("Custom Color")
        }
    }

    /// To choose it by. The background itself is so dark or so light that nobody could tell one from another.
    public var swatch: Shade {
        var tone = ground(isDark: true) ?? Perceived(Shade(0x101215))
        (tone.lightness, tone.chroma) = (0.46, min(tone.chroma * 4, 0.12))
        return tone.shade
    }

    /// The most a color of one's own may tint the background at standard strength.
    static let mostChroma = (dark: 0.03, light: 0.01)

    /// The background it makes at standard strength. Nil for the standard, whose tones are given.
    func ground(isDark: Bool) -> Perceived? {
        switch self {
        case .graphite: return nil
        case .neutral: return Perceived(Shade(isDark ? 0x121212 : 0xF5F5F5))
        case .midnight: return Perceived(Shade(isDark ? 0x0C121D : 0xF2F5FB))
        case .forest: return Perceived(Shade(isDark ? 0x0C140F : 0xF2F6F3))
        case .umber: return Perceived(Shade(isDark ? 0x17100C : 0xF8F4F2))
        case .plum: return Perceived(Shade(isDark ? 0x160F17 : 0xF8F4F8))
        case .own(let shade):
            var ground = Perceived(shade)
            // A light tint looks as strong as a dark one with a third of its chroma.
            ground.chroma = isDark ? min(ground.chroma, Self.mostChroma.dark) : min(ground.chroma / 3, Self.mostChroma.light)
            ground.lightness = isDark ? 0.181 : 0.97
            return ground
        }
    }
}

extension Look.Surround {
    public var name: String {
        switch self {
        case .toolbar: loc("Match Toolbar")
        case .background: loc("Match Background")
        case .white: loc("White")
        case .lightGray: loc("Light Gray")
        case .middleGray: loc("Middle Gray")
        case .darkGray: loc("Dark Gray")
        case .black: loc("Black")
        case .own: loc("Custom Color")
        }
    }

    /// Nil where it follows the rest of the window.
    public var shade: Shade? {
        switch self {
        case .toolbar, .background: nil
        case .white: .white
        case .lightGray: Shade(0xBFBFBF)
        case .middleGray: Shade(0x777777)
        case .darkGray: Shade(0x333333)
        case .black: .black
        case .own(let shade): shade
        }
    }
}
