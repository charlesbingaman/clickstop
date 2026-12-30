import AppKit
import Shortcuts
import SwiftUI

/// Passes on key presses and scrolling in the shooting window. SwiftUI has no way to
/// hear a scroll over a plain view, or a bare arrow key without giving something focus.
@MainActor
final class InputMonitor {
    /// The shooting window. Its popovers count too, so that a key can close what it opened.
    weak var window: NSWindow?
    /// Which keys someone has chosen, and how scrolling behaves.
    var settings: ScreenSettings?
    /// Copy and Paste for photos.
    let clipboard = PhotoClipboard()
    /// Does what a command says that is not about the screen itself. False if it cannot be done now.
    var run: (KeyCommand) -> Bool = { _ in false }

    /// The Escape key first ends what speaks or works by itself. False if nothing does.
    var interrupts: () -> Bool = { false }

    /// Whether something lies over the screen that keeps keys and scrolling to itself.
    var isCovered: () -> Bool = { false }
    /// Takes keys that come before the cursor is in the field of what lies there. True when it used the event.
    var onEarlyKey: (NSEvent) -> Bool = { _ in false }

    /// Each returns true when it used the event.
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onKeyUp: (NSEvent) -> Bool = { _ in false }
    var onScroll: (_ steps: Int, _ place: CGPoint) -> Bool = { _, _ in false }
    /// Whether scrolling changes something at this place, measured from the window's top left.
    var wantsScroll: (_ place: CGPoint) -> Bool = { _ in false }

    private var monitor: Any?
    private var travel: CGFloat = 0
    /// Whether the scroll that is going on began over something it changes.
    private var isOurs = false
    private var lastScroll: TimeInterval = 0

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// SwiftUI dims menu items only when their menu opens. A shortcut pressed before that would find the item as it was
    /// back then: dead after a sheet has closed, or working where it should not.
    private static func refreshMenus() {
        for case let menu? in NSApp.mainMenu?.items.map(\.submenu) ?? [] { menu.delegate?.menuNeedsUpdate?(menu) }
    }

    /// Keys with Command and the like belong to the menu bar, except those that no item there listens for.
    private func isForScreen(_ event: NSEvent) -> Bool {
        guard !event.isPlain else { return true }
        guard let keys = settings?.keys else { return false }
        let strokes = KeyStroke.readings(of: event)
        return strokes.contains(where: keys.isUsed) && !strokes.contains(where: keys.isInMenu)
    }

    /// Whether the last key was Shift-Tab. By the time a view hears that it has the keyboard, Shift may be up again.
    static var tabsBack = false

    private func handle(_ event: NSEvent) -> Bool {
        if event.type == .keyDown { Self.tabsBack = event.keyCode == 48 && event.modifierFlags.contains(.shift) }
        if event.type == .keyDown, event.keyCode == 53, event.isPlain, interrupts() { return true }
        // Never held back by a sheet or a text field, or something held down would stay down.
        if event.type == .keyUp { return onKeyUp(event) }
        if event.type == .keyDown, event.modifierFlags.contains(.command) { Self.refreshMenus() }
        guard let window, let source = event.window, window.attachedSheet == nil else { return false }
        // Space, the arrows and Tab belong to the control that someone went to with Tab.
        if event.type == .keyDown, !isCovered(), KeyWalk.shared.owns(event) { return false }
        if isCovered() { return event.type == .keyDown && source === window && !(source.firstResponder is NSText) && onEarlyKey(event) }
        if event.type == .keyDown {
            // The sidebar keeps the keyboard after a click on a shoot, and would take Select All for itself.
            if source === window, source.firstResponder is NSTableView, event.isSelectAll, clipboard.selectAll() { return true }
            guard source === window || source.parent === window, !(source.firstResponder is NSText), isForScreen(event) else { return false }
            // With Full Keyboard Access, Space and the arrows belong to the control that has the focus.
            if NSApp.isFullKeyboardAccessEnabled, source.firstResponder !== source, [36, 48, 49, 123, 124, 125, 126].contains(event.keyCode) {
                return false
            }
            if onKey(event) { return true }
            // Where Tab has nothing else to do, it goes to the first control.
            return KeyWalk.step(for: event).map { !NSApp.isFullKeyboardAccessEnabled && KeyWalk.shared.go($0, in: source) } ?? false
        }
        let controls = settings?.controls ?? Controls()
        guard source === window, controls.scrolls else { return false }
        let height = event.window?.contentView?.bounds.height ?? 0
        let place = CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)
        // Someone who scrolls through a list must not change a control that comes under the pointer.
        // A trackpad says when a scroll begins. For a wheel, a short rest does.
        if event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty && event.timestamp - lastScroll > 0.3) {
            isOurs = wantsScroll(place)
        }
        lastScroll = event.timestamp
        guard isOurs, wantsScroll(place) else {
            travel = 0
            return false
        }
        // The glide after a trackpad swipe would run past the wanted value.
        guard event.momentumPhase.isEmpty else { return true }
        if event.phase == .began { travel = 0 }
        let delta = (abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) ? event.scrollingDeltaY : -event.scrollingDeltaX) * (controls.isReversed ? -1 : 1)
        if event.hasPreciseScrollingDeltas {
            travel += delta
            let reach = controls.reach.points, steps = (travel / reach).rounded(.towardZero)
            travel -= steps * reach
            return steps == 0 || onScroll(Int(steps), place)
        }
        // One notch of a mouse wheel is one step, however fast it turns.
        return delta == 0 || onScroll(delta > 0 ? 1 : -1, place)
    }
}

/// Tells the monitor which window it belongs to.
struct WindowFinder: NSViewRepresentable {
    let found: (NSWindow?) -> Void

    final class Finder: NSView {
        var found: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() { found?(window) }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.found = found
        return view
    }

    func updateNSView(_ view: Finder, context: Context) {}
}

/// Says where a view is in its window right now, measured from the window's top left.
struct PlaceFinder: NSViewRepresentable {
    @MainActor
    final class Place {
        fileprivate weak var view: NSView?

        var frame: CGRect {
            guard let view, let content = view.window?.contentView else { return .zero }
            let frame = view.convert(view.bounds, to: nil)
            return CGRect(x: frame.minX, y: content.bounds.height - frame.maxY, width: frame.width, height: frame.height)
        }
    }

    let place: Place

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        place.view = view
        return view
    }

    /// A view on its way out is updated once more, and must not take the place of the one that follows it.
    func updateNSView(_ view: NSView, context: Context) {}
}
