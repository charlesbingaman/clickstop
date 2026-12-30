import AppKit
import CommandBox
import Shortcuts
import SwiftUI
import Words

/// Where the command bar stands in the title bar. How much room it has there depends on what stands beside it.
enum BarPlace {
    case shooting, simple, library, culling

    /// The least in which something can be typed. With less room, only the sign and the key are left, and the box brings a line of its own.
    static let least: CGFloat = 200
    /// From here on, the title bar has room for the name of the camera, too.
    static let wide: CGFloat = 1440

    /// What the title at the left and the buttons at the right leave in the middle, or nil if there is not even room for the key.
    /// - Parameter modes: how many shooting modes stand in the middle, too.
    func width(in window: CGFloat, modes: Int = 0) -> CGFloat? {
        let beside: CGFloat = modes == 0 ? 0 : 8 + 36 * CGFloat(modes)
        // Measured with a camera whose name is long, and with some points to spare: if one is missing, the Mac hides several buttons. In a narrow window it is not written out.
        let name: CGFloat = window < Self.wide ? 0 : 150
        let taken: CGFloat = switch self {
        case .shooting: 890 + name
        case .simple: 775 + name
        case .culling: 880
        // The search field grows by 50 points as soon as someone types in it, and the longest order takes 30 more than the usual one.
        case .library: 1150
        }
        let room = window - taken - beside
        if room >= Self.least { return min(room, modes == 0 ? 420 : 320) }
        // Every other button there is reached by the key or the menu as well, but not as quickly.
        return switch self {
        case .shooting: modes > 0 && window < 1140 ? nil : 84
        case .library: window < 1240 ? nil : 84
        case .simple, .culling: 84
        }
    }
}

/// The command bar: a line to type in that is always there, in the middle of the title bar. What it offers opens right below it.
struct CommandBarItem: CustomizableToolbarContent {
    let box: BoxModel
    let place: BarPlace
    var model: ShootingModel?

    var body: some CustomizableToolbarContent {
        if #available(macOS 26, *) {
            // It has its own glass. The toolbar's would be one piece with that of the shooting modes beside it.
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    private var item: some CustomizableToolbarContent {
        ToolbarItem(id: "box", placement: .principal) {
            if let model { BarBesideModes(box: box, place: place, model: model) } else { CommandBar(box: box, place: place, modes: 0) }
        }
    }
}

/// With a camera, its modes stand in the middle, too.
private struct BarBesideModes: View {
    let box: BoxModel
    let place: BarPlace
    @ObservedObject var model: ShootingModel

    var body: some View {
        let modes = model.shootingModes.count
        CommandBar(box: box, place: place, modes: modes == 0 && model.value(of: .mode) != nil ? 2 : modes).equatable()
    }
}

private struct CommandBar: View, Equatable {
    @ObservedObject var box: BoxModel
    let place: BarPlace
    let modes: Int

    nonisolated static func == (a: Self, b: Self) -> Bool { a.place == b.place && a.modes == b.modes }

    var body: some View {
        if let width = place.width(in: box.windowWidth, modes: modes) {
            let isWide = width >= BarPlace.least
            Group {
                if box.isOpen, box.isInBar, isWide { BoxEntry(box: box, isInBar: true) } else { BarLabel(width: width) }
            }
            .frame(width: width, height: 36)
            // Not a button of SwiftUI: with one of this shape, the Mac leaves the whole item out of a new toolbar.
            .overlay { BarSeat(box: box, isWide: isWide, isTyping: box.isOpen && box.isInBar) }
            .modifier(BarGround(isTyping: box.isOpen && box.isInBar))
        }
    }
}

/// What stands there while nobody types.
private struct BarLabel: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            BarSign()
            if width >= BarPlace.least {
                Text(width >= 370 ? loc("Type what you want, like f8, ISO 100") : width >= 230 ? loc("Type what you want") : loc("Type a command")).font(BarSign.font).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
            }
            CommandKey(command: .commandBox)
        }
        .padding(.leading, 14)
        .padding(.trailing, 9)
        .frame(width: width, height: 36)
        .accessibilityHidden(true)
    }
}

/// The sign of a line for commands. A magnifying glass would say the same as the search field beside it in the library.
struct BarSign: View {
    /// Every letter as wide as the next, as where commands are typed.
    static let font = Font.system(size: 12.5, design: .monospaced)

    var body: some View { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).accessibilityHidden(true) }
}

private struct BarGround: ViewModifier {
    let isTyping: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular.interactive(!isTyping), in: Capsule()).overlay { rim }
        } else {
            content.background(Theme.ink.opacity(0.07), in: Capsule()).overlay { rim }
        }
    }

    /// Where the letters go, as the Mac shows it on its own fields.
    private var rim: some View { Capsule().strokeBorder(Color.accentColor.opacity(isTyping ? 0.7 : 0), lineWidth: 2).allowsHitTesting(false).animation(.easeOut(duration: 0.14), value: isTyping) }
}

/// Lies over the bar and takes the click or the touch. It also tells the box where the bar is, so that what it offers opens right
/// below, and whether one can type there.
private struct BarSeat: NSViewRepresentable {
    let box: BoxModel
    let isWide: Bool
    let isTyping: Bool
    @Environment(\.keys) private var keys

    func makeNSView(context: Context) -> SeatView { SeatView(box) }

    func updateNSView(_ seat: SeatView, context: Context) {
        (seat.isWide, seat.isTyping) = (isWide, isTyping)
        let words = loc("Type what you want: every command in one line")
        seat.toolTip = isTyping ? nil : keys.shortcut(for: .commandBox).map { "\(words) (\($0.title))" } ?? words
    }

    final class SeatView: NSView {
        private weak var box: BoxModel?
        var isWide = false { didSet { if isWide != oldValue { box?.barHasMoved(); window?.invalidateCursorRects(for: self) } } }
        var isTyping = false { didSet { if isTyping != oldValue { window?.invalidateCursorRects(for: self) } } }

        init(_ box: BoxModel) {
            self.box = box
            super.init(frame: .zero)
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            setAccessibilityLabel("Type what you want")
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // View > Customize Toolbar draws every item once more, in no window that holds a toolbar.
            if window?.holdsToolbar == true { box?.bar = self }
            box?.barHasMoved()
        }

        /// While someone types, the field below has the pointer.
        override func hitTest(_ point: NSPoint) -> NSView? { isTyping ? nil : super.hitTest(point) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        /// Or a click that slips a little would move the window.
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) { box?.toggle() }
        override func resetCursorRects() { if isWide, !isTyping { addCursorRect(bounds, cursor: .iBeam) } }
        override func isAccessibilityElement() -> Bool { !isTyping }
        override func accessibilityPerformPress() -> Bool {
            box?.toggle()
            return true
        }
    }
}

extension BarSeat.SeatView {
    /// The middle of the bar, from the left edge of this window, if it is on screen there.
    func middle(in window: NSWindow?) -> CGFloat? {
        guard let window, let own = self.window, !isHiddenOrHasHiddenAncestor, bounds.width > 0 else { return nil }
        // In full screen it lies in another window, which is just as wide.
        return own.convertToScreen(convert(bounds, to: nil)).midX - window.frame.minX
    }
}

/// What the box needs to know of the bar.
@MainActor protocol CommandBarSeat: NSView {
    var isWide: Bool { get }
    func middle(in window: NSWindow?) -> CGFloat?
}

extension BarSeat.SeatView: CommandBarSeat {}
