import Foundation
import Words

/// Every color of one part of the app, worked out from a `Look`, so that they match whatever is chosen: each keeps its
/// distance in lightness from the background, takes on its hue, and text always has enough contrast.
/// With the standard choices they are the values of the design system, to the last digit.
public struct Tones: Equatable, Sendable {
    public enum Role: Int, CaseIterable, Sendable {
        /// The background of the window.
        case ground
        /// The title and the toolbar.
        case bar
        /// Panels, dials and cards on it.
        case panel
        /// What is in use or under the pointer.
        case raised
        /// A quiet border.
        case edge
        /// Borders of fields and small marks.
        case line
        case soft, ink
        /// The index dot and the shutter. Their white ring keeps them apart from any background.
        case accent
        /// Other things in the accent color, which have no ring.
        case mark
        case onAccent
        /// Words in the accent color.
        case words
        /// The Mac's own orange, for what needs a look. Words are written in it too.
        case alert
        /// What is around a photo and around the live view, with the text on it.
        case aroundPhoto, onAroundPhoto
        case aroundLive, onAroundLive
    }

    public enum Scheme: Sendable { case light, dark, black }

    public let scheme: Scheme
    /// Whether panels need a border, because they are hard to tell from the background.
    public let hasEdges: Bool
    private var shades: [Shade]

    public var isDark: Bool { scheme != .light }

    public subscript(role: Role) -> Shade {
        get { shades[role.rawValue] }
        set { shades[role.rawValue] = newValue }
    }

    // MARK: Values of the design system

    private static let given: [Role] = [.ground, .bar, .panel, .raised, .edge, .line, .soft, .ink, .accent, .words]
    private static let dark = [0x101215, 0x1C1C1C, 0x1A1D22, 0x262A31, 0x30343B, 0x7A828D, 0xA9B0B9, 0xF4F5F6, 0x1A50FF, 0x8EA6FF]
    private static let black = [0x000000, 0x000000, 0x101215, 0x262A31, 0x30343B, 0x7A828D, 0xA9B0B9, 0xF4F5F6, 0x1A50FF, 0x8EA6FF]
    private static let strongDark = [0x000000, 0x000000, 0x101215, 0x262A31, 0x7A828D, 0xB4BAC2, 0xD3D7DB, 0xFFFFFF, 0x2F62FF, 0xB8C6FF]
    private static let light = [0xF4F5F6, 0xEAEAEA, 0xFFFFFF, 0xE6E8EA, 0xD0D4D8, 0x6F7781, 0x4B525B, 0x101215, 0x1A50FF, 0x0B3FE0]
    private static let strongLight = [0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xE6E8EA, 0x6F7781, 0x3A4049, 0x2E343B, 0x000000, 0x0B3FE0, 0x0831B0]

    /// How much of the background's color the others take on. Text takes little, or it would look dyed.
    private static func share(_ role: Role, isDark: Bool) -> Double {
        switch role {
        case .bar: isDark ? 1.15 : 1.5
        case .panel: isDark ? 1.15 : 0.5
        case .raised: isDark ? 1.3 : 1.7
        case .edge: isDark ? 1.3 : 2.2
        case .line: isDark ? 1.1 : 3.5
        case .soft: isDark ? 0.9 : 3.5
        case .ink: isDark ? 0.12 : 2.2
        default: 1
        }
    }

    /// What text and marks must reach on every background they can lie on.
    static let least: [(role: Role, contrast: Double)] = [(.ink, 7), (.soft, 4.5), (.words, 4.5), (.line, 3)]

    // MARK: Working them out

    /// - Parameters:
    ///   - isStrong: The Mac's Increase Contrast, which counts more than what was chosen here.
    ///   - isBesidePhoto: For what lies next to a large photo. If the color around the photo is a strong one, it sets the hue there.
    public init(_ look: Look, in place: Look.Place, isDark: Bool, isStrong: Bool = false, isBesidePhoto: Bool = false) {
        let isBlack = isDark && (look.appearance == .black || (look.appearance == .auto && look.darkIsBlack))
        let scheme: Scheme = isBlack ? .black : isDark ? .dark : .light
        let contrast = isStrong ? 1 : look.contrast
        var tint = look[tintOf: place]
        if isBesidePhoto, case .own(let shade) = look[surroundOf: .photo], Perceived(shade).chroma > 0.02 { tint = .own(shade) }
        self.scheme = scheme
        hasEdges = isBlack || contrast >= 0.5
        shades = Array(repeating: .black, count: Role.allCases.count)

        let normal = scheme == .light ? Self.light : scheme == .dark ? Self.dark : Self.black
        let strong = isDark ? Self.strongDark : Self.strongLight
        let ground = tint.ground(isDark: isDark)
        for (index, role) in Self.given.enumerated() {
            var tone = Perceived(Shade(normal[index]))
            if contrast > 0 { tone = tone.mixed(with: Perceived(Shade(strong[index])), by: contrast) }
            if role != .accent, role != .words {
                if let ground {
                    tone.hue = ground.hue
                    tone.chroma = ground.chroma * look.strength * Self.share(role, isDark: isDark)
                } else {
                    tone.chroma *= look.strength
                }
            }
            self[role] = tone.shade
        }
        // A strong tint darkens some hues more than others, so what must be read is measured and not assumed.
        let grounds = [self[.ground], self[.bar], self[.panel], self[.raised]]
        for (role, contrast) in Self.least { self[role] = Self.readable(self[role], on: grounds, contrast, isLight: isDark) }
        self[.mark] = Self.readable(self[.accent], on: [self[.ground], self[.panel]], 3, isLight: isDark)
        self[.onAccent] = .white
        // On a light background the Mac's usual orange has half the contrast that words need, so it is the one for Increase Contrast.
        self[.alert] = Self.readable(Shade(isDark ? 0xFF9230 : 0xC55300), on: grounds, 4.5, isLight: isDark)

        // Nothing is around a photo in the library, but the same tones serve what opens there.
        for (role, text, place) in [(Role.aroundPhoto, Role.onAroundPhoto, Look.Place.photo), (.aroundLive, .onAroundLive, .shooting)] {
            let surround = look[surroundOf: place]
            let around = surround.shade ?? self[surround == .toolbar ? .bar : .ground]
            self[role] = around
            self[text] = around.contrast(with: .black) >= around.contrast(with: .white) ? .black : .white
        }
    }

    /// The nearest color that has enough contrast on all of these.
    static func readable(_ shade: Shade, on grounds: [Shade], _ contrast: Double, isLight: Bool) -> Shade {
        func isEnough(_ shade: Shade) -> Bool { grounds.allSatisfy { $0.contrast(with: shade) >= contrast } }
        guard !isEnough(shade) else { return shade }
        var tone = Perceived(shade)
        while tone.lightness > 0, tone.lightness < 1 {
            tone.lightness += isLight ? 0.01 : -0.01
            let shade = tone.shade
            if isEnough(shade) { return shade }
        }
        return isLight ? .white : .black
    }

    /// What to say about judging photos with this around them. Nil if there is nothing to say against it.
    public static func remark(on around: Shade) -> String? {
        let tone = Perceived(around)
        if tone.chroma > 0.02 { return loc("A colored surround changes how the colors of a photo look.") }
        if tone.lightness < 0.35 { return loc("On a dark surround, photos look brighter and flatter than they will in print.") }
        if tone.lightness > 0.9 { return loc("On a light surround, photos look darker than on middle gray, much like a print on paper.") }
        return nil
    }
}
