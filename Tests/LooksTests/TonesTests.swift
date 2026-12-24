import Foundation
import Testing
@testable import Looks

struct TonesTests {
    private func hexes(_ tones: Tones) -> [Int] {
        [Tones.Role.ground, .bar, .panel, .raised, .edge, .line, .soft, .ink, .accent, .words].map { tones[$0].hex }
    }

    private func look(_ change: (inout Look) -> Void) -> Look {
        var look = Look()
        change(&look)
        return look
    }

    /// The tokens of the design system, which nobody should have to compare by hand.
    @Test func standardIsTheDesignSystem() {
        let look = Look()
        #expect(hexes(Tones(look, in: .shooting, isDark: true))
            == [0x101215, 0x1C1C1C, 0x1A1D22, 0x262A31, 0x30343B, 0x7A828D, 0xA9B0B9, 0xF4F5F6, 0x1A50FF, 0x8EA6FF])
        #expect(hexes(Tones(look, in: .library, isDark: false))
            == [0xF4F5F6, 0xEAEAEA, 0xFFFFFF, 0xE6E8EA, 0xD0D4D8, 0x6F7781, 0x4B525B, 0x101215, 0x1A50FF, 0x0B3FE0])
        #expect(hexes(Tones(look, in: .shooting, isDark: true, isStrong: true))
            == [0x000000, 0x000000, 0x101215, 0x262A31, 0x7A828D, 0xB4BAC2, 0xD3D7DB, 0xFFFFFF, 0x2F62FF, 0xB8C6FF])
        #expect(hexes(Tones(look, in: .shooting, isDark: false, isStrong: true))
            == [0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xE6E8EA, 0x6F7781, 0x3A4049, 0x2E343B, 0x000000, 0x0B3FE0, 0x0831B0])
    }

    /// Around the live view and around a photo it looks like the title and the toolbar, whatever the look.
    @Test func aroundThePictureIsTheToolbar() {
        for tint in Look.Tint.all {
            for appearance in Look.Appearance.allCases {
                for isDark in [true, false] {
                    let tones = Tones(look { ($0.tint, $0.appearance) = (tint, appearance) }, in: .shooting, isDark: isDark)
                    #expect(tones[.aroundLive] == tones[.bar] && tones[.aroundPhoto] == tones[.bar])
                }
            }
        }
    }

    @Test func namedColorsAreAsDrawn() {
        let grounds: [(Look.Tint, Int, Int)] = [(.neutral, 0x121212, 0xF5F5F5), (.midnight, 0x0C121D, 0xF2F5FB), (.forest, 0x0C140F, 0xF2F6F3),
                                                (.umber, 0x17100C, 0xF8F4F2), (.plum, 0x160F17, 0xF8F4F8)]
        for (tint, dark, light) in grounds {
            for (isDark, hex) in [(true, dark), (false, light)] {
                let ground = Tones(look { $0.tint = tint }, in: .shooting, isDark: isDark)[.ground], wanted = Shade(hex)
                // They all share one lightness, so the last digit may differ.
                for part in [\Shade.red, \.green, \.blue] { #expect(abs(ground[keyPath: part] - wanted[keyPath: part]) <= 1.51 / 255, "\(tint) \(ground.hex)") }
            }
        }
    }

    /// Whatever is chosen, text can be read, marks can be seen and panels stand apart.
    @Test func everyChoiceMatches() {
        // Every hue, strong and weak, light and dark, as a color of one's own.
        let own = stride(from: 0.0, to: 2 * .pi, by: .pi / 9).flatMap { hue in
            [(0.3, 0.2), (0.7, 0.3), (0.95, 0.05)].map { Look.Tint.own(Perceived(lightness: $0.0, chroma: $0.1, hue: hue).shade) }
        }
        for tint in Look.Tint.all + own + [.own(.black), .own(.white)] {
            for appearance in Look.Appearance.allCases {
                for isDark in [true, false] {
                    for strength in [0, 1, Look.strongest] {
                        for contrast in [0, 0.3, 1.0] {
                            let look = look { ($0.tint, $0.appearance, $0.strength, $0.contrast) = (tint, appearance, strength, contrast) }
                            check(Tones(look, in: .shooting, isDark: isDark), "\(tint) \(appearance) \(strength) \(contrast)")
                        }
                    }
                }
            }
        }
    }

    private func check(_ tones: Tones, _ name: String) {
        let grounds = [Tones.Role.ground, .bar, .panel, .raised]
        for (role, least) in [(Tones.Role.ink, 7.0), (.soft, 4.5), (.words, 4.5), (.alert, 4.5), (.line, 3)] {
            for ground in grounds {
                let contrast = tones[role].contrast(with: tones[ground])
                if contrast < least - 0.03 { Issue.record("\(name): \(role) on \(ground) has only \(contrast)") }
            }
        }
        if tones[.mark].contrast(with: tones[.panel]) < 2.97 { Issue.record("\(name): blue marks") }
        if tones[.onAroundPhoto].contrast(with: tones[.aroundPhoto]) < 4.5 { Issue.record("\(name): text around the photo") }
        if tones[.panel] == tones[.ground], !tones.hasEdges { Issue.record("\(name): panels melt into the background") }
        // All the backgrounds share a hue, or have none.
        let ground = Perceived(tones[.ground]), raised = Perceived(tones[.raised])
        if ground.chroma > 0.02, raised.chroma > 0.02, abs(remainder(ground.hue - raised.hue, 2 * .pi)) > 0.35 { Issue.record("\(name): two hues") }
    }

    @Test func moreContrastNeverMeansLess() {
        for appearance in [Look.Appearance.light, .dark, .black] {
            var last = 0.0
            for step in 0...10 {
                let look = look { ($0.appearance, $0.contrast) = (appearance, Double(step) / 10) }
                let tones = Tones(look, in: .shooting, isDark: appearance != .light), contrast = tones[.soft].contrast(with: tones[.panel])
                #expect(contrast >= last - 0.05)
                last = contrast
            }
        }
    }

    @Test func blackIsOnlyForTheDark() {
        #expect(Tones(look { $0.appearance = .black }, in: .library, isDark: true)[.ground] == .black)
        // Black is off on an OLED display, however strong the tint is.
        for tint in Look.Tint.all + [.own(Shade(0x0000FF))] {
            let tones = Tones(look { ($0.appearance, $0.tint, $0.strength) = (.black, tint, Look.strongest) }, in: .shooting, isDark: true)
            #expect(tones[.ground].hex == 0 && tones[.bar].hex == 0, "\(tint)")
        }
        #expect(Tones(look { $0.appearance = .auto }, in: .library, isDark: true).scheme == .dark)
        #expect(Tones(look { $0.darkIsBlack = true }, in: .library, isDark: true).scheme == .black)
        #expect(Tones(look { $0.darkIsBlack = true }, in: .library, isDark: false).scheme == .light)
        // It is a choice of Auto. Dark stays dark.
        #expect(Tones(look { ($0.appearance, $0.darkIsBlack) = (.dark, true) }, in: .library, isDark: true).scheme == .dark)
    }

    @Test func eachPlaceCanHaveItsOwn() {
        var look = look { ($0.tint, $0.surround) = (.plum, .black) }
        look.choosePerPlace(true)
        // Nothing changes until one of them is chosen anew.
        #expect(look[tintOf: .library] == .plum && look[surroundOf: .shooting] == .black)
        look[tintOf: .library] = .forest
        look[surroundOf: .shooting] = .white
        #expect(look[tintOf: .shooting] == .plum && look[surroundOf: .photo] == .black)
        let tones = Tones(look, in: .shooting, isDark: true)
        #expect(tones[.aroundLive] == .white && tones[.aroundPhoto] == .black && tones[.onAroundLive] == .black && tones[.onAroundPhoto] == .white)
        look.choosePerPlace(false)
        #expect(look[tintOf: .library] == .plum && look[surroundOf: .shooting] == .black)
    }

    @Test func surroundsThatFollow() {
        #expect(Tones(look { $0.surround = .middleGray }, in: .photo, isDark: false)[.aroundPhoto].hex == 0x777777)
        let match = Tones(look { ($0.surround, $0.tint) = (.background, .midnight) }, in: .library, isDark: true)
        #expect(match[.aroundPhoto] == match[.ground])
        // A strong color around the photo sets the hue of the panels beside it, and a gray one does not.
        let wine = look { ($0.surround, $0.tint) = (.own(Shade(0x6B1028)), .forest) }
        let beside = Tones(wine, in: .library, isDark: true, isBesidePhoto: true)
        #expect(abs(remainder(Perceived(beside[.panel]).hue - Perceived(Shade(0x6B1028)).hue, 2 * .pi)) < 0.2)
        #expect(Tones(wine, in: .library, isDark: true)[.panel] != beside[.panel])
        let gray = look { $0.tint = .forest }
        #expect(Tones(gray, in: .library, isDark: true, isBesidePhoto: true) == Tones(gray, in: .library, isDark: true))
    }

    @Test func colorsThereAndBack() {
        for hex in [0x000000, 0xFFFFFF, 0x1A50FF, 0x777777, 0xFF0000, 0x00FF00, 0x123456] { #expect(Perceived(Shade(hex)).shade.hex == hex) }
        // Too strong for a display: weaker, but the same hue and lightness.
        let wild = Perceived(lightness: 0.5, chroma: 0.6, hue: 2.5), tame = Perceived(wild.shade)
        #expect(tame.chroma < 0.3 && abs(tame.hue - 2.5) < 0.05 && abs(tame.lightness - 0.5) < 0.01)
    }

    @Test func remarks() {
        #expect(Tones.remark(on: Shade(0x777777)) == nil && Tones.remark(on: Shade(0xBFBFBF)) == nil)
        #expect(Tones.remark(on: .black) != nil && Tones.remark(on: .white) != nil && Tones.remark(on: Shade(0x6B1028)) != nil)
    }

    @Test func saving() throws {
        let look = look { ($0.appearance, $0.tint, $0.surround, $0.glass, $0.contrast) = (.black, .own(Shade(0x6B1028)), .own(.white), .clear, 0.4) }
        #expect(try JSONDecoder().decode(Look.self, from: JSONEncoder().encode(look)) == look)
        // From another version: unknown values and missing ones fall back to the standard, one by one.
        let odd = Data(#"{"appearance":"Sepia","contrast":7,"strength":2}"#.utf8)
        let read = try JSONDecoder().decode(Look.self, from: odd)
        #expect(read.appearance == .auto && read.contrast == 1 && read.strength == 2 && read.tint == .graphite)
    }
}
