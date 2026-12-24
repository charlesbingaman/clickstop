import AppKit

/// Passes on key presses and scrolling in the shooting window. SwiftUI has no way to
/// hear a scroll over a plain view, or a bare arrow key without giving something focus.
@MainActor
final class InputMonitor {
    static let windowTitle = "OpenTether"

    /// Each returns true when it used the event.
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onScroll: (_ steps: Int, _ place: CGPoint) -> Bool = { _, _ in false }
    /// Whether scrolling changes something at this place, measured from the window's top left.
    var wantsScroll: (_ place: CGPoint) -> Bool = { _ in false }

    private var monitor: Any?
    private var travel: CGFloat = 0

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard event.window?.title == Self.windowTitle else { return false }
        if event.type == .keyDown {
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  !(event.window?.firstResponder is NSText) else { return false }
            return onKey(event)
        }
        let height = event.window?.contentView?.bounds.height ?? 0
        let place = CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)
        guard wantsScroll(place) else {
            travel = 0
            return false
        }
        // The glide after a trackpad swipe would run past the wanted value.
        guard event.momentumPhase.isEmpty else { return true }
        if event.phase == .began { travel = 0 }
        let delta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) ? event.scrollingDeltaY : -event.scrollingDeltaX
        if event.hasPreciseScrollingDeltas {
            travel += delta
            let steps = (travel / 24).rounded(.towardZero)
            travel -= steps * 24
            return steps == 0 || onScroll(Int(steps), place)
        }
        // One notch of a mouse wheel is one step, however fast it turns.
        return delta == 0 || onScroll(delta > 0 ? 1 : -1, place)
    }
}
