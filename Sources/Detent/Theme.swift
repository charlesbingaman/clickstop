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
    static let ground = color(0x101215)
    static let panel = color(0x1A1D22)
    static let raised = color(0x262A31)
    static let line = color(0x7A828D)
    static let soft = color(0xA9B0B9)
    static let ink = color(0xF4F5F6)
    /// Marks where to read and what to press next, and nothing else.
    static let accent = color(0x1A50FF)
    static let onAccent = Color.white
    static let alert = Color.orange
    /// Neutral, because a tinted surround changes how a photo's color is judged.
    static let photoGround = color(0x777777)

    static let gap: CGFloat = 12
    static let notch: CGFloat = 3
    static let control: CGFloat = 6
    static let panelCorner: CGFloat = 10

    /// The Mac's own typeface.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }

    /// Barlow, for headings and the values on the dials.
    static func display(_ size: CGFloat) -> Font { .custom("BarlowSemiCondensed-SemiBold", fixedSize: size) }

    private static func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// The small label that shows which key does the same thing.
struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(Theme.text(12))
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: Theme.notch))
            .accessibilityHidden(true)
    }
}

// MARK: Liquid Glass

/// Glass is for controls that float over the picture, and for nothing else. Toolbars, sheets,
/// popovers and menus bring their own. Before macOS 26 a standard material takes its place.
extension View {
    @ViewBuilder func floatingGlass<Outline: Shape>(in shape: Outline, tint: Color? = nil, isInteractive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(tint).interactive(isInteractive), in: shape)
        } else {
            background(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.regularMaterial), in: shape)
        }
    }

    /// A button that floats over the picture. Only the main action is prominent.
    @ViewBuilder func floatingButton(isProminent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if isProminent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if isProminent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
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
