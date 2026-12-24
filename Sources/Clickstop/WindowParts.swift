import AppKit
import SwiftUI

/// The first place of every toolbar in the main window. It is there in each mode, so what follows it never moves.
struct MarkItem: CustomizableToolbarContent {
    var body: some CustomizableToolbarContent {
        if #available(macOS 26, *) {
            // Not a button, so it does not get the glass of one.
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    private var item: some CustomizableToolbarContent {
        ToolbarItem(id: "mark", placement: .navigation) {
            ClickstopMark().frame(width: 24, height: 24).accessibilityHidden(true)
        }
        .customizationBehavior(.disabled)
    }
}

/// The second place: one button that is as wide with every symbol.
struct LeadingButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        (self.title, symbol, self.action) = (title, systemImage, action)
    }

    var body: some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(systemName: symbol).frame(width: 20) }
        }
    }
}

/// A segmented picker for the main window's toolbar, made once and handed from toolbar to toolbar. Each mode has a toolbar
/// of its own, and with it SwiftUI's picker is built anew: its words then slide to their places while they are on screen.
struct KeptPicker: View {
    let segments: Segments
    let chosen: Binding<Int>
    let tip: String

    var body: some View {
        ZStack {
            // Never seen or pressed. From it the toolbar takes the name for Customize Toolbar, and the menu for when it is full.
            Picker(segments.name, selection: chosen) {
                ForEach(segments.words.indices, id: \.self) { Text(segments.words[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: segments.size.width, height: segments.size.height)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            KeptSegments(segments: segments, chosen: chosen, tip: tip)
        }
    }
}

private struct KeptSegments: NSViewRepresentable {
    let segments: Segments
    let chosen: Binding<Int>
    let tip: String

    func makeNSView(context: Context) -> SegmentSeat { SegmentSeat(for: segments) }
    func updateNSView(_ seat: SegmentSeat, context: Context) { seat.show(chosen, tip: tip) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SegmentSeat, context: Context) -> CGSize? { segments.size }
}

/// Where the picker sits in one toolbar. View > Customize Toolbar draws all items once more, outside of a window.
/// They get a copy there, so that the picker itself stays in the toolbar.
final class SegmentSeat: NSView {
    private let kept: Segments
    private var shown: Segments
    private var chosen = Binding.constant(-1)
    private var tip = ""

    init(for kept: Segments) {
        (self.kept, shown) = (kept, kept.copied())
        super.init(frame: CGRect(origin: .zero, size: kept.size))
        addSubview(shown)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window?.toolbar != nil, kept.superview !== self else { return }
        shown.removeFromSuperview()
        shown = kept
        shown.show(chosen, tip: tip)
        shown.setFrameOrigin(.zero)
        addSubview(shown)
    }

    /// The place of the chosen word, or -1.
    func show(_ chosen: Binding<Int>, tip: String) {
        (self.chosen, self.tip) = (chosen, tip)
        if shown.superview === self { shown.show(chosen, tip: tip) }
    }
}

/// The picker itself. It keeps its size whatever room it has: a new toolbar starts with none, and the words would follow.
final class Segments: NSView {
    let size: CGSize
    let name: String
    let words: [String]
    private let room: CGFloat
    private let control: NSSegmentedControl
    private var chosen = Binding.constant(-1)

    /// With this much room around each word.
    init(_ name: String, _ words: [String], room: CGFloat) {
        (self.name, self.words, self.room) = (name, words, room)
        control = NSSegmentedControl(labels: words, trackingMode: .selectOne, target: nil, action: nil)
        control.controlSize = .large
        // VoiceOver reads the cell and not the control around it.
        control.cell?.setAccessibilityLabel(name)
        if #available(macOS 26, *) {
            // As the system's own picker in a toolbar, which is as high as the buttons beside it.
            control.controlSize = .extraLarge
            let font = control.font ?? .systemFont(ofSize: NSFont.systemFontSize)
            let widths = words.map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + room }
            for (index, width) in widths.enumerated() { control.setWidth(width, forSegment: index) }
            size = CGSize(width: widths.reduce(CGFloat(4 + 4 * words.count), +), height: 36)
        } else {
            size = control.fittingSize
        }
        super.init(frame: CGRect(origin: .zero, size: size))
        control.target = self
        control.action = #selector(press)
        control.frame = bounds
        addSubview(control)
    }

    required init?(coder: NSCoder) { nil }

    func copied() -> Segments { Segments(name, words, room: room) }

    func show(_ chosen: Binding<Int>, tip: String) {
        self.chosen = chosen
        select(chosen.wrappedValue)
        if control.toolTip != tip { control.toolTip = tip }
    }

    private func select(_ index: Int) { if control.selectedSegment != index { control.selectedSegment = index } }

    @objc private func press() {
        chosen.wrappedValue = control.selectedSegment
        // What was not taken does not look chosen.
        select(chosen.wrappedValue)
    }
}

extension View {
    /// The glass of a toolbar button, for what does without that of the toolbar.
    @ViewBuilder func ownGlass() -> some View {
        if #available(macOS 26, *) {
            // The toolbar leaves less room beside what has no glass from it.
            glassEffect(.regular, in: .capsule).padding(.horizontal, 4)
        } else {
            self
        }
    }
}

/// Which sidebar, with the names under which its width and whether it is open are kept.
enum SidebarPlace: String {
    case library = "Library", marks = "Marks"

    var shows: String { "shows\(rawValue)Sidebar" }
    var width: String { "\(rawValue.lowercased())SidebarWidth" }
}

/// A list beside the content, below a toolbar that reaches across the window. The sidebar of a NavigationSplitView
/// reaches up beside the toolbar and pushes its buttons along, and an HSplitView forgets how wide it was.
struct SidebarSplit<Sidebar: View, Content: View>: View {
    @AppStorage private var isShown: Bool
    @AppStorage private var width: Double
    @ViewState private var room = 1100.0
    private let sidebar: Sidebar
    private let content: Content

    init(_ place: SidebarPlace, @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder content: () -> Content) {
        _isShown = AppStorage(wrappedValue: true, place.shows, store: Storage.defaults)
        _width = AppStorage(wrappedValue: SidebarEdge.usual, place.width, store: Storage.defaults)
        (self.sidebar, self.content) = (sidebar(), content())
    }

    /// Narrower than asked for only while the content would have too little room, beside a wide inspector.
    private var shown: Double {
        min(max(width, SidebarEdge.widths.lowerBound), min(SidebarEdge.widths.upperBound, max(room - 420, SidebarEdge.widths.lowerBound)))
    }

    var body: some View {
        HStack(spacing: 0) {
            if isShown {
                sidebar.matchedPane().frame(width: shown)
                SidebarEdge(width: $width, shown: shown)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { room = $0 }
    }
}

/// The line between a sidebar and the content. It is dragged to resize the sidebar.
struct SidebarEdge: View {
    static let widths = 200.0...340.0
    static let usual = 240.0

    @Binding var width: Double
    let shown: Double

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            // Wider than the line, so it can be caught.
            .overlay { EdgeHandle(width: shown, set: set) { width = Self.usual }.frame(width: 11) }
            .zIndex(1)
            .help("Drag to resize. Double-click to reset.")
            .accessibilityElement()
            .accessibilityLabel("Resize the sidebar")
            .accessibilityValue("\(Int(shown)) points")
            .accessibilityAdjustableAction { set(shown + ($0 == .increment ? 20 : -20)) }
    }

    private func set(_ new: Double) { width = min(max(new.rounded(), Self.widths.lowerBound), Self.widths.upperBound) }
}

/// In AppKit, which also puts the pointer back by itself when the sidebar is hidden or moves away under it.
private struct EdgeHandle: NSViewRepresentable {
    let width: Double
    let set: (Double) -> Void
    let reset: () -> Void

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) { (view.width, view.set, view.reset) = (width, set, reset) }

    final class Handle: NSView {
        var width = 0.0
        var set: (Double) -> Void = { _ in }
        var reset: () -> Void = {}
        private var start: (x: CGFloat, width: Double)?

        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

        override func mouseDown(with event: NSEvent) {
            start = event.clickCount == 2 ? nil : (event.locationInWindow.x, width)
            if event.clickCount == 2 { reset() }
        }

        override func mouseDragged(with event: NSEvent) {
            if let start { set(start.width + event.locationInWindow.x - start.x) }
        }

        override func mouseUp(with event: NSEvent) { start = nil }
    }
}

extension View {
    /// One color behind the toolbar, from edge to edge and the same in every mode. Without it the columns of the
    /// window reach up behind the toolbar, and their edges cut through its buttons. Belongs around all of the window.
    func plainToolbar() -> some View {
        toolbarBackground(.hidden, for: .windowToolbar)
            .overlay(alignment: .top) {
                Color.clear.frame(height: 0).background(Theme.bar, ignoresSafeAreaEdges: .top).allowsHitTesting(false)
            }
            .background(FullScreenBar().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

/// The second place of the toolbar where there is a sidebar.
struct SidebarButton: View {
    @AppStorage private var isShown: Bool

    init(_ place: SidebarPlace) { _isShown = AppStorage(wrappedValue: true, place.shows, store: Storage.defaults) }

    var body: some View {
        LeadingButton(isShown ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.left") { isShown.toggle() }
            .help("\(isShown ? "Hide" : "Show") the list on the left (⌃⌘S)")
    }
}
