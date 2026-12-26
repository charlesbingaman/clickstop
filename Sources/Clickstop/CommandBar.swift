import AppKit
import CommandBox
import Shortcuts
import SwiftUI

let barTry = ProcessInfo.processInfo.environment["BAR_TRY"] ?? "a"
@MainActor func dumpBar(_ why: String) {
    for window in NSApp.windows { guard let bar = window.toolbar else { continue }
        var text = "\(barTry) \(why) window \(window.frame.width)"
        for item in bar.items { text += "\n   \(item.itemIdentifier.rawValue) visible \(item.isVisible) frame \(item.view.map { "\($0.frame) fit \($0.fittingSize) intrinsic \($0.intrinsicContentSize) in \($0.window != nil)" } ?? "none") prio \(item.visibilityPriority.rawValue)" }
        text += "\n   centered \(bar.centeredItemIdentifiers.map(\.rawValue))\n"
        FileHandle.standardError.write(Data(text.utf8))
    }
}

/// Where the command bar stands in the title bar. How much room it has there depends on what stands beside it.
enum BarPlace {
    case shooting, simple, library, culling

    /// The least in which something can be typed. With less room, only the sign and the key are left, and the box brings a line of its own.
    static let least: CGFloat = 200
    /// From here on, the title bar has room for the name of the camera, too.
    static let wide: CGFloat = 1400

    /// What the title at the left and the buttons at the right leave in the middle, or nil if there is not even room for the key.
    /// - Parameter modes: how many shooting modes stand in the middle, too.
    func width(in window: CGFloat, modes: Int = 0) -> CGFloat? {
        let beside: CGFloat = modes == 0 ? 0 : 8 + 36 * CGFloat(modes)
        // Measured with a camera whose name is long. In a narrow window it is not written out.
        let name: CGFloat = window < Self.wide ? 0 : 150
        let taken: CGFloat = switch self {
        case .shooting: 860 + name
        case .simple: 775 + name
        case .culling: 760
        case .library: 1000
        }
        let room = window - taken - beside
        if room >= Self.least { return min(room, modes == 0 ? 420 : 320) }
        // Every other button there is reached by the key or the menu as well, but not as quickly.
        return self == .shooting && modes > 0 && window < 1140 ? nil : 84
    }
}

/// The command bar: a line to type in that is always there, in the middle of the title bar. What it offers opens right below it.
struct CommandBarItem: CustomizableToolbarContent {
    let box: BoxModel
    let place: BarPlace
    var model: ShootingModel?

    var body: some CustomizableToolbarContent {
        if #available(macOS 26, *), barTry != "c" {
            // It has its own glass. The toolbar's would be one piece with that of the shooting modes beside it.
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    private var item: some CustomizableToolbarContent {
        ToolbarItem(id: "box", placement: .principal) {
            if barTry == "f" { Text("Plain words in the middle") } else if let model { BarBesideModes(box: box, place: place, model: model) } else { CommandBar(box: box, place: place, modes: 0) }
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
                if box.isOpen, box.isInBar, isWide {
                    BoxEntry(box: box, isInBar: true)
                } else {
                    Button { box.toggle() } label: { BarLabel(width: width) }
                        .buttonStyle(.plain)
                        .tip("Type what you want: every command in one line", .commandBox)
                        .accessibilityLabel("Type what you want")
                }
            }
            .frame(width: width, height: 36)
            .background { BarSeat(box: box, isWide: isWide) }
            .modifier(BarGround(isOpen: box.isOpen))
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
                Text(width >= 330 ? "Type what you want, like f8, ISO 100" : "Type what you want").font(BarSign.font).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
            }
            CommandKey(command: .commandBox)
        }
        .padding(.leading, 14)
        .padding(.trailing, 9)
        .frame(width: width, height: 36)
        .contentShape(Capsule())
    }
}

/// The sign of a line for commands. A magnifying glass would say the same as the search field beside it in the library.
struct BarSign: View {
    /// Every letter as wide as the next, as where commands are typed.
    static let font = Font.system(size: 12.5, design: .monospaced)

    var body: some View { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).accessibilityHidden(true) }
}

private struct BarGround: ViewModifier {
    let isOpen: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if barTry == "b" { content.background(Color.gray.opacity(0.3), in: Capsule()) } else if #available(macOS 26, *) {
            content.glassEffect(.regular.interactive(!isOpen), in: Capsule()).overlay { rim }
        } else {
            content.background(Theme.ink.opacity(0.07), in: Capsule()).overlay { rim }
        }
    }

    /// Where the letters go, as the Mac shows it on its own fields.
    private var rim: some View { Capsule().strokeBorder(Color.accentColor.opacity(isOpen ? 0.7 : 0), lineWidth: 2).allowsHitTesting(false).animation(.easeOut(duration: 0.14), value: isOpen) }
}

/// Tells the box where the bar is, so that what it offers opens right below, and whether one can type there.
private struct BarSeat: NSViewRepresentable {
    let box: BoxModel
    let isWide: Bool

    func makeNSView(context: Context) -> SeatView { SeatView(box) }
    func updateNSView(_ seat: SeatView, context: Context) { seat.isWide = isWide }

    final class SeatView: NSView {
        private weak var box: BoxModel?
        var isWide = false { didSet { if isWide != oldValue { box?.barHasMoved() } } }

        init(_ box: BoxModel) {
            self.box = box
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // View > Customize Toolbar draws every item once more, in no window that holds a toolbar.
            if window?.holdsToolbar == true { box?.bar = self }
            box?.barHasMoved()
            if barTry == "d", let window { Task { try? await Task.sleep(for: .milliseconds(300)); var v: NSView? = self; while let x = v { x.invalidateIntrinsicContentSize(); x.needsLayout = true; v = x.superview }; window.layoutIfNeeded() } }
            if barTry == "e" { Task { try? await Task.sleep(for: .milliseconds(300)); box?.windowWidth += 20 } }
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
