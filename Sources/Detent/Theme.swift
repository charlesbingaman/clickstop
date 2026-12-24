import AppKit
import SwiftUI

/// In the macOS 27 SDK `@State` is a macro whose plugin ships only with Xcode. Naming
/// the type picks the property wrapper, so Apple's Command Line Tools are enough.
typealias ViewState<Value> = SwiftUI.State<Value>

/// The Detent look in one place: black first and one blue. Structure and behavior follow Apple's
/// Human Interface Guidelines, so controls are the system's own. The brand is in the color,
/// the dials and the few large words.
/// https://claude.ai/artifact/1X5Rg2gJdkb56zvCfsqhEw
enum Theme {
    static let ground = color(0x101215, highContrast: 0x000000)
    static let panel = color(0x1A1D22, highContrast: 0x101215)
    static let raised = color(0x262A31)
    static let line = color(0x7A828D, highContrast: 0xB4BAC2)
    static let soft = color(0xA9B0B9, highContrast: 0xD3D7DB)
    static let ink = color(0xF4F5F6, highContrast: 0xFFFFFF)
    /// Marks where to read and what to press next, and nothing else.
    static let accent = color(0x1A50FF, highContrast: 0x2F62FF)
    static let onAccent = Color.white
    static let alert = Color.orange
    /// Behind the toolbar. The color that macOS itself puts there in full screen, so a window looks the same.
    static let bar = color(0x1C1C1C)
    /// Around the live view and photos, like the toolbar. Neutral, because a tinted surround changes how a photo's
    /// color is judged. A choice of others follows in Settings.
    static let photoGround = bar

    static let gap: CGFloat = 12
    static let notch: CGFloat = 3
    static let control: CGFloat = 6
    static let panelCorner: CGFloat = 14

    /// The Mac's own typeface.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }

    /// Barlow, for headings and the values on the dials.
    static func display(_ size: CGFloat) -> Font { .custom("BarlowSemiCondensed-SemiBold", fixedSize: size) }

    private static func color(_ hex: Int) -> Color {
        Color(nsColor: solid(hex))
    }

    /// Follows Increase Contrast in the Mac's accessibility settings.
    private static func color(_ hex: Int, highContrast: Int) -> Color {
        let normal = solid(hex), strong = solid(highContrast)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            return match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua ? strong : normal
        })
    }

    private static func solid(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

/// The small label that shows which key does the same thing.
struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(Theme.text(11))
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
            .accessibilityHidden(true)
    }
}

// MARK: Liquid Glass

/// Glass is for controls that float over the picture, and for nothing else. Toolbars, sheets,
/// popovers and menus bring their own. Before macOS 26 a standard material takes its place.
/// A tint marks what is switched on, as a solid fill.
extension View {
    @ViewBuilder func floatingGlass<Outline: Shape>(in shape: Outline, tint: Color? = nil, isInteractive: Bool = false) -> some View {
        if let tint {
            // Glass dims its tint when another app is in front, and dark text would vanish on it.
            background(tint, in: shape)
        } else if #available(macOS 26, *) {
            // A touch of black keeps white text readable over a white picture.
            glassEffect(.regular.tint(.black.opacity(0.35)).interactive(isInteractive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}

extension View {
    /// Room for words at the round ends of the glass that macOS 26 draws around a toolbar button. It is made
    /// for symbols and leaves words 6 points. Belongs on the label, so that the whole capsule can be clicked.
    @ViewBuilder func toolbarWords() -> some View {
        if #available(macOS 26, *) { padding(.horizontal, 6) } else { self }
    }
}

/// Glass shapes that are drawn together, which is faster and lets them flow into each other.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

extension View {
    /// Out of use, and it looks so. In a form, an icon without a border stays as bright as before.
    func dimmed(_ isOff: Bool) -> some View {
        disabled(isOff).opacity(isOff ? 0.3 : 1)
    }

    /// The remark below a group in a form, which would otherwise hang at the right edge.
    func formFooter() -> some View {
        foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
    }
}

extension View {
    /// A sheet keeps the app from quitting. This is for those that hold nothing that could be lost.
    @ViewBuilder func allowsQuitting() -> some View {
        if #available(macOS 15.4, *) { presentationPreventsAppTermination(false) } else { self }
    }
}
