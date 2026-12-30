import AppKit
import Looks
import SwiftUI

/// In the macOS 27 SDK `@State` is a macro whose plugin ships only with Xcode. Naming
/// the type picks the property wrapper, so Apple's Command Line Tools are enough.
typealias ViewState<Value> = SwiftUI.State<Value>

/// The Clickstop look in one place: one blue, and backgrounds that match. Structure and behavior follow Apple's
/// Human Interface Guidelines, so controls are the system's own. The brand is in the color,
/// the dials and the few large words.
/// https://claude.ai/artifact/1X5Rg2gJdkb56zvCfsqhEw
///
/// The colors are worked out in `Tones` from what was chosen in Settings, for the part of the app that they are used in.
enum Theme {
    static let ground = Tone(.ground), bar = Tone(.bar), panel = Tone(.panel), raised = Tone(.raised)
    static let edge = Tone(.edge), line = Tone(.line), soft = Tone(.soft), ink = Tone(.ink)
    /// The dot on a dial and the shutter, with a ring around them. It marks where to read and what to press next, and nothing else.
    static let accent = Tone(.accent)
    /// The same blue where there is no ring, light enough to stand out from any panel.
    static let mark = Tone(.mark)
    static let onAccent = Tone(.onAccent)
    /// What needs a look, in signs and in words.
    static let alert = Tone(.alert)
    /// Around photos and around the live view: like the toolbar, unless something else was chosen.
    static let photoGround = Tone(.aroundPhoto), onPhotoGround = Tone(.onAroundPhoto), liveGround = Tone(.aroundLive)

    static let gap: CGFloat = 12
    static let notch: CGFloat = 3
    static let control: CGFloat = 6
    static let panelCorner: CGFloat = 14

    /// The Mac's own typeface.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }

    /// Barlow, for headings and the values on the dials.
    static func display(_ size: CGFloat) -> Font { .custom("BarlowSemiCondensed-SemiBold", fixedSize: size) }
}

/// A color by its role. Which color that is depends on where it is used, so it is only looked up when it is drawn.
struct Tone: ShapeStyle {
    private enum Source: Hashable, Sendable { case role(Tones.Role), clear }

    private let source: Source
    private var strength = 1.0

    init(_ role: Tones.Role) { source = .role(role) }
    private init(_ source: Source) { self.source = source }

    static let clear = Tone(Source.clear)

    func opacity(_ part: Double) -> Tone {
        var tone = self
        tone.strength *= part
        return tone
    }

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        var color = switch source {
        case .role(let role): Color(environment.looked.tones[role]).resolve(in: environment)
        case .clear: Color.clear.resolve(in: environment)
        }
        color.opacity *= Float(strength)
        return color
    }
}

extension Tone: View {
    var body: some View { Rectangle().fill(self) }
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

extension View {
    /// The text colors of the look. The second is for quieter text, because the Mac's own gray has too little contrast on a
    /// light tint. The third has to be faint: the Mac fills buttons, sliders and the lines in a form with it.
    func inked() -> some View { foregroundStyle(Theme.ink, Theme.soft, Theme.ink.opacity(0.15)) }
}

extension Text {
    /// SwiftUI's own version for a text ignores what `inked` says and takes half of the first color.
    func foregroundStyle(_ level: HierarchicalShapeStyle) -> some View { modifier(TextLevel(level: level)) }
}

private struct TextLevel: ViewModifier {
    let level: HierarchicalShapeStyle

    func body(content: Content) -> some View { content.foregroundStyle(level) }
}

// MARK: Liquid Glass

/// Glass is for controls that float over the picture, and for nothing else. Toolbars, sheets,
/// popovers and menus bring their own. Before macOS 26 a standard material takes its place.
/// How clear it is can be chosen in Settings > Appearance.
extension View {
    /// - Parameter fill: Marks what is switched on, as a solid fill.
    func floatingGlass<Outline: Shape>(in shape: Outline, fill: AnyShapeStyle? = nil, isInteractive: Bool = false) -> some View {
        modifier(FloatingGlass(shape: shape, fill: fill, isInteractive: isInteractive))
    }

    /// Below words over a photo, which are read and not pressed.
    func captionGround<Outline: Shape>(in shape: Outline) -> some View { modifier(CaptionGround(shape: shape)) }

    /// A pop-up whose words can be read over any photo. Its glass comes from the Mac and turns as dark or as bright as what
    /// is below, so a layer of the panel's color goes on it, more or less of it as chosen for the glass.
    func matchedPopover<Inside: View>(isPresented: Binding<Bool>, arrowEdge: Edge, @ViewBuilder content: @escaping () -> Inside) -> some View {
        popover(isPresented: isPresented, arrowEdge: arrowEdge) { content().walksByKeys().modifier(PopoverGround()) }
    }

    /// A list or a form at the side of the window, which would otherwise be gray in every look. The boxes of a form
    /// are a little darker than what they lie on, so it needs the brighter tone.
    func matchedPane(_ tone: Tone = Theme.bar) -> some View { scrollContentBackground(.hidden).background(tone) }

    /// A border where a panel would melt into the background: on black, and with strong contrast.
    func edged(_ corner: CGFloat = Theme.panelCorner) -> some View { modifier(Edged(corner: corner)) }
}

private struct FloatingGlass<Outline: Shape>: ViewModifier {
    let shape: Outline
    let fill: AnyShapeStyle?
    let isInteractive: Bool

    @Environment(\.looked) private var looked
    @Environment(\.controlActiveState) private var state

    func body(content: Content) -> some View {
        surface(content)
            // Clear glass lies on a dark layer, so what is on it is light in every appearance.
            .environment(\.colorScheme, looked.onGlass.isDark ? .dark : .light)
            .environment(\.looked, looked.onGlass)
    }

    @ViewBuilder private func surface(_ content: Content) -> some View {
        if let fill {
            // Glass dims its tint when another app is in front, and dark text would vanish on it.
            content.background(fill, in: shape)
        } else if looked.glass == .solid {
            content.background(Theme.panel, in: shape).overlay { shape.stroke(Theme.edge, lineWidth: 1).allowsHitTesting(false) }
        } else if #available(macOS 26, *) {
            content
                .background { if losesTint { shape.fill(tintInBackground) } }
                // Dark glass has a bright rim of its own. White glass on white has none. Below the effect, because glass that
                // is drawn together covers what lies on it from outside.
                .overlay { if looked.tones.hasEdges, !looked.onGlass.isDark { shape.stroke(Theme.edge, lineWidth: 1).allowsHitTesting(false) } }
                .glassEffect(glass.interactive(isInteractive), in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }

    /// While another app is in front, the Mac takes the tint away from all but clear glass, and white words over a white
    /// photo could not be read. Clickstop often stands beside Lightroom then, so a layer of the same color takes its place.
    private var losesTint: Bool { state == .inactive && looked.glass != .clear }

    /// Measured over a black, a gray and a white photo: as bright as the tint it replaces, so that nothing jumps when another
    /// app comes to the front. White words have at least 4.5 to 1 on it.
    private var tintInBackground: Color {
        let tones = looked.tones, isTinted = looked.glass == .tinted
        return looked.isDark ? Color(tones[.raised]).opacity(isTinted ? 0.77 : 0.6) : Color(tones[.panel]).opacity(isTinted ? 0.47 : 0.84)
    }

    @available(macOS 26, *) private var glass: Glass {
        // A layer in the color of the chosen look keeps the words readable over a picture of the same brightness. Not black, or
        // the buttons would be black holes in a dark photo. White takes more: over a dark photo the glass would be gray, and
        // what is on it would look switched off.
        let tones = looked.onGlass.tones
        switch looked.glass {
        // Apple's advice is a dark layer of 35 percent. White words on it have too little contrast over a white picture.
        // Clear glass darkens its layer, so a little of the text color goes into it, or it would be darker than the panels.
        case .clear: return .clear.tint(Color(Perceived(tones[.raised]).mixed(with: Perceived(tones[.ink]), by: 0.08).shade).opacity(0.74))
        case .tinted: return .regular.tint(Color(tones[looked.isDark ? .raised : .ground]).opacity(0.75))
        case .standard, .solid: return .regular.tint(looked.isDark ? Color(tones[.raised]).opacity(0.55) : .white.opacity(0.7))
        }
    }
}

private struct CaptionGround<Outline: Shape>: ViewModifier {
    let shape: Outline
    @Environment(\.looked) private var looked

    @ViewBuilder func body(content: Content) -> some View {
        if looked.glass == .solid {
            content.background(Theme.panel, in: shape)
        } else {
            // As bright as the glass beside it. In the dark the material alone is too gray below white words over a white picture.
            content.background(looked.isDark ? Theme.raised.opacity(0.35) : Theme.panel.opacity(0.7), in: shape).background(.regularMaterial, in: shape)
        }
    }
}

private struct PopoverGround: ViewModifier {
    @Environment(\.looked) private var opener
    private var looked: Looked { opener.offGlass }

    private var strength: Double {
        switch looked.glass {
        case .clear: 0.7
        case .standard: 0.75
        case .tinted: 0.85
        case .solid: 1
        }
    }

    func body(content: Content) -> some View {
        content.background(Theme.panel.opacity(strength), ignoresSafeAreaEdges: .all)
            // Clear glass is dark in Light too, and what opens from it would be.
            .environment(\.colorScheme, looked.isDark ? .dark : .light)
            .environment(\.looked, looked)
    }
}

private struct Edged: ViewModifier {
    let corner: CGFloat
    @Environment(\.looked) private var looked

    func body(content: Content) -> some View {
        content.overlay {
            if looked.tones.hasEdges { RoundedRectangle(cornerRadius: corner).strokeBorder(Theme.edge, lineWidth: 1).allowsHitTesting(false) }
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

extension View {
    /// The one button in a toolbar that goes on. Toolbars take over the window's text color, which is dark in the light appearance.
    func prominentInToolbar() -> some View { modifier(ProminentInToolbar()) }
}

private struct ProminentInToolbar: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlActiveState) private var state

    func body(content: Content) -> some View {
        // The Mac takes the blue away while another app is in front, and dims the words of a button that is off by itself.
        content.buttonStyle(.keyed(.borderedProminent)).foregroundStyle(isEnabled && state != .inactive ? Theme.onAccent : Theme.ink)
    }
}

/// A button that lies on the background of the window and not over a picture. Glass has nothing to show there and turns
/// black on black, so it has the color of the panels. That is close to the background in every look, so the border is
/// brighter than theirs, and always there.
struct PanelButton: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isOn: isOn) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool

        @ViewState private var isPointedAt = false
        @Environment(\.isEnabled) private var isEnabled

        private var ground: Tone {
            isOn ? Theme.ink.opacity(0.85) : isEnabled && (isPointedAt || configuration.isPressed) ? Theme.raised : Theme.panel
        }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Theme.panelCorner)
            configuration.label
                .foregroundStyle(isOn ? Theme.ground : Theme.ink)
                .opacity(isEnabled ? 1 : 0.5)
                .background(ground, in: shape)
                .overlay { shape.strokeBorder(Theme.line.opacity(0.75), lineWidth: 1).allowsHitTesting(false) }
                .onHover { isPointedAt = $0 }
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
