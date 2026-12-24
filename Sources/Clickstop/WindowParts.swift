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
