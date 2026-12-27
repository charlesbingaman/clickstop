import AppKit
import Combine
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
        // Already there, it goes with the whole bar into the window for full screen, or back.
        if kept.superview === self, window?.holdsToolbar == true { kept.takeGlass() }
        takePlace()
    }

    /// The bar can move to another window without a new seat, when the window goes to full screen and back.
    override func layout() {
        super.layout()
        takePlace()
    }

    private func takePlace() {
        guard kept.superview !== self, let window, window.holdsToolbar else { return }
        shown.removeFromSuperview()
        kept.takeBack(shown)
        shown = kept
        shown.show(chosen, tip: tip)
        shown.setFrameOrigin(.zero)
        addSubview(shown)
        shown.takeGlass()
    }

    /// The place of the chosen word, or -1.
    func show(_ chosen: Binding<Int>, tip: String) {
        (self.chosen, self.tip) = (chosen, tip)
        if shown.superview === self { shown.show(chosen, tip: tip) }
    }
}

extension NSWindow {
    /// Makes the Mac measure what is in the toolbar once more. When a window becomes much smaller or larger in one step, it goes on
    /// with the old widths of what has changed with it: buttons stay in the menu at the end, or lie on each other.
    func layOutToolbar() {
        for item in toolbar?.items ?? [] {
            var next = item.view
            while let view = next {
                view.invalidateIntrinsicContentSize()
                (view.needsUpdateConstraints, view.needsLayout) = (true, true)
                next = view.superview
            }
            item.view?.window?.layoutIfNeeded()
        }
    }

    /// Whether some buttons are in the menu at the end of the toolbar.
    private var hidesToolbarItems: Bool { toolbar.map { ($0.visibleItems?.count ?? $0.items.count) < $0.items.count } ?? false }

    /// The Mac takes buttons out of the menu at the end only when the window gets another width. One point does it, and back again.
    func bringBackToolbarItems() {
        guard hidesToolbarItems, !styleMask.contains(.fullScreen), !inLiveResize else { return }
        let frame = frame
        setFrame(CGRect(x: frame.minX, y: frame.minY, width: frame.width + 1, height: frame.height), display: true)
        setFrame(frame, display: true)
    }

    /// Whether the toolbar of a window lies in this one. In full screen it does so in another window, together with the title
    /// bar, and that says that it has no toolbar.
    var holdsToolbar: Bool {
        if toolbar != nil { return true }
        guard !isSheet else { return false }
        return NSApp.windows.contains { $0.toolbar != nil && $0.standardWindowButton(.closeButton)?.window === self }
    }
}

/// The picker itself: the system's control as it is, with its glass, its slide and its sounds for VoiceOver. It keeps its size
/// whatever room it has: a new toolbar starts with none, and the words would follow.
final class Segments: NSView {
    let size: CGSize
    let name: String
    let words: [String]
    private let room: CGFloat
    private let control: NSSegmentedControl
    private var chosen = Binding.constant(-1)
    private var spares: [Segments] = []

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
            let widths = Self.widths(for: words.map { ($0 as NSString).size(withAttributes: [.font: font]).width }, room: room)
            for (index, width) in widths.enumerated() { control.setWidth(width, forSegment: index) }
            size = Self.size(for: widths)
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

    /// How the system draws it on macOS 26 and 27: glass four points inside the bar all round, five points between two words,
    /// and never narrower than high. It takes that room in any case, so a narrower word would push the ends out of the bar.
    static let margin: CGFloat = 4, gap: CGFloat = 5, height: CGFloat = 36

    static func widths(for words: [CGFloat], room: CGFloat) -> [CGFloat] {
        words.map { max($0.rounded(.up) + room, height - 2 * margin) }
    }

    static func size(for widths: [CGFloat]) -> CGSize {
        CGSize(width: widths.reduce(2 * margin + gap * CGFloat(max(widths.count - 1, 0)), +), height: height)
    }

    /// One that looks the same. Each new toolbar wants one for a moment, so the last is used again.
    func copied() -> Segments { spares.popLast() ?? Segments(name, words, room: room) }

    func takeBack(_ copy: Segments) { if copy !== self, spares.isEmpty { spares.append(copy) } }

    func show(_ chosen: Binding<Int>, tip: String) {
        self.chosen = chosen
        select(chosen.wrappedValue)
        if control.toolTip != tip { control.toolTip = tip }
    }

    /// Put into a toolbar that is on screen already, the system's control has the glass that slides only at times (macOS 27.4): at
    /// others it takes the flat kind, which jumps, and keeps it. A word that is set again once it is there always gets it the right
    /// one. Each toolbar is a new chance to lose it.
    func takeGlass() {
        guard let word = words.first else { return }
        control.setLabel("", forSegment: 0)
        control.setLabel(word, forSegment: 0)
        // Handed over at the end of a slide, the glass stays half a point from its place until something asks for it again.
        Task {
            control.needsDisplay = true
            try? await Task.sleep(for: .seconds(0.3))
            control.needsDisplay = true
        }
    }

    private var source: AnyObject?
    private var link: AnyCancellable?

    /// Chooses each new word by itself. Shown by SwiftUI it would come with a new layout of the whole toolbar, which takes longer
    /// than a frame, just when the glass starts to slide.
    func follow(_ source: AnyObject, _ changes: some Publisher<Int, Never>) {
        guard self.source !== source else { return }
        self.source = source
        link = changes.removeDuplicates().dropFirst().sink { [weak self] in self?.select($0) }
    }

    /// The glass slides there also when a key or the camera chose the word. Set plainly, it would jump.
    func select(_ index: Int) {
        guard control.selectedSegment != index else { return }
        let slides = window != nil && control.selectedSegment >= 0 && index >= 0
        if #available(macOS 26, *), slides, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.animate(.smooth(duration: 0.3)) { control.selectedSegment = index }
        } else {
            control.selectedSegment = index
        }
    }

    @objc private func press() {
        chosen.wrappedValue = control.selectedSegment
        // What was not taken does not look chosen.
        select(chosen.wrappedValue)
    }

    // MARK: Waiting for the glass

    private var slide: Slide?

    /// Runs when the glass has come to rest, or at once where none slides. Of several, only the last one runs.
    /// - Parameter holdsBar: the rest of the toolbar still belongs to what was left, so clicks on it go nowhere until then.
    func afterSlide(holdsBar: Bool = false, _ action: @escaping () -> Void) {
        slide?.stop()
        slide = nil
        guard #available(macOS 26, *), let window, window.isVisible, !isHiddenOrHasHiddenAncestor, !visibleRect.isEmpty,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return action() }
        slide = Slide(of: control, holdsBar: holdsBar) { [weak self] in
            self?.slide = nil
            action()
        }
    }
}

/// Watches the glass of a control until it has arrived. The system says for none of its own slides when that is, but the glass is
/// a layer whose place can be read.
@MainActor
private final class Slide: NSObject {
    private let control: NSControl
    private let action: () -> Void
    private var link: CADisplayLink?
    private var monitor: Any?
    private var places: [CGRect] = []
    private var hasMoved = false
    private var still = 0
    private let start = CACurrentMediaTime()

    init(of control: NSControl, holdsBar: Bool, _ action: @escaping () -> Void) {
        (self.control, self.action) = (control, action)
        super.init()
        link = control.displayLink(target: self, selector: #selector(look))
        link?.add(to: .main, forMode: .common)
        if holdsBar {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.isForOldBar(event) ?? false } ? nil : event
            }
        }
        // A window that is covered up gets no frames.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.end()
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func end() {
        guard link != nil else { return }
        stop()
        action()
    }

    @objc private func look() {
        let new = Self.frames(in: control.layer)
        let moved = new.count == places.count ? zip(new, places).map { max(abs($0.minX - $1.minX), abs($0.maxX - $1.maxX)) }.max() ?? 0 : .infinity
        if !places.isEmpty, moved >= 0.15 { hasMoved = true }
        places = new
        still = moved < 0.15 ? still + 1 : 0
        // It takes a few frames until it leaves, and the flat kind of switch never does.
        if still >= 3, hasMoved || CACurrentMediaTime() - start > 0.3 { end() }
    }

    private static func frames(in layer: CALayer?) -> [CGRect] { (layer?.sublayers ?? []).flatMap { [$0.frame] + frames(in: $0) } }

    private func isForOldBar(_ event: NSEvent) -> Bool {
        guard let window = control.window, let source = event.window else { return false }
        // What the old toolbar has opened goes away with it.
        guard source === window else { return source.parent === window }
        guard let root = window.contentView?.superview else { return false }
        var bar: NSView = control
        while let next = bar.superview, next !== root { bar = next }
        let place = event.locationInWindow
        return bar.frame.contains(root.convert(place, from: nil)) && !control.bounds.contains(control.convert(place, from: nil))
    }
}

extension View {
    /// The glass of a toolbar button, for what does without that of the toolbar.
    @ViewBuilder func ownGlass() -> some View {
        if #available(macOS 26, *) {
            // The toolbar leaves less room beside what has no glass from it.
            // It lights up when pressed, as the toolbar's does.
            glassEffect(.regular.interactive(), in: .capsule).padding(.horizontal, 4)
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
