import AppKit
import SwiftUI

/// Tab goes from one control to the next in every window, sheet and panel, the arrow keys change what has the focus, and Space presses it.
/// The Mac does this only while Keyboard Navigation is on in System Settings, and leaves out all buttons and menus otherwise.
/// Where it is on, the Mac's own way stays.
@MainActor
final class KeyWalk {
    static let shared = KeyWalk()

    /// The window in which someone has gone to a control with Tab. There, Space and the arrows belong to that control.
    private weak var walked: NSWindow?
    private var monitor: Any?
    /// The shooting window has keys of its own, and Tab is one of them. It asks for a step where Tab has nothing else to do.
    weak var main: NSWindow?
    /// For a control with several rows in it, such as the choices in the Export window: true while there is another row in it to go to.
    /// Its menus are no stops of their own then.
    var rows: (window: () -> NSWindow?, step: (Int) -> Bool)?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { event in
            MainActor.assumeIsolated { event.window.map { KeyWalk.shared.handle(event, in: $0) } ?? false } ? nil : event
        }
    }

    /// Whether a key belongs to the control that has the focus, and to no command.
    func owns(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, let window = event.window, !NSApplication.shared.isFullKeyboardAccessEnabled else { return false }
        if Self.step(for: event) != nil { return takesTab(in: window) || Self.panel(of: window) != nil }
        return isWalking(in: window) && (Self.arrow(for: event) != nil || Self.isPress(event) || event.keyCode == 53)
    }

    /// A panel that hangs on something in the window. The window often keeps the keys when it opens.
    private static func panel(of window: NSWindow) -> NSWindow? {
        guard window.attachedSheet == nil else { return nil }
        return window.childWindows?.last { $0.isVisible && $0.canBecomeKey && !stops(in: $0).isEmpty }
    }

    /// In the shooting window only once someone is on the way from control to control, or in a field of it.
    private func takesTab(in window: NSWindow) -> Bool {
        guard window === main else { return !(window is NSSavePanel) }
        guard let holder = Self.holder(in: window), let content = window.contentView, holder.isDescendant(of: content) else { return false }
        return walked === window || holder is NSTextField
    }

    /// The large areas for photos have the focus too, and their keys are commands.
    private func isWalking(in window: NSWindow) -> Bool { walked === window && (window.firstResponder is KeyStop.Spot || window.firstResponder is NSControl) }

    /// Tab and Shift-Tab.
    static func step(for event: NSEvent) -> Int? {
        guard event.keyCode == 48, event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        return event.modifierFlags.contains(.shift) ? -1 : 1
    }

    private static func arrow(for event: NSEvent) -> KeyArrow? {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return nil }
        return KeyArrow(rawValue: event.keyCode)
    }

    /// Return is left to the window's own button for it.
    private static func isPress(_ event: NSEvent) -> Bool { event.keyCode == 49 && event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) }

    /// True when it used the event.
    func handle(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard !NSApplication.shared.isFullKeyboardAccessEnabled else { return false }
        guard event.type == .keyDown else {
            // After a click in the shooting window, the keys are for the camera and the photos again.
            if walked != nil, window === main || window.parent === main, window.firstResponder is KeyStop.Spot { window.makeFirstResponder(nil) }
            walked = nil
            return false
        }
        if turnsPage(event, in: window) { return true }
        if let step = Self.step(for: event) {
            // Before the control hears that it has the keys, Shift may be up again.
            InputMonitor.tabsBack = step < 0
            if let rows, rows.window() === window, rows.step(step) { return true }
            if let panel = Self.panel(of: window) {
                panel.makeKey()
                return go(step, in: panel)
            }
            return takesTab(in: window) && go(step, in: window)
        }
        guard isWalking(in: window) else { return false }
        // Esc gives the shooting window its own keys back.
        if event.keyCode == 53, window === main {
            walked = nil
            return window.makeFirstResponder(nil)
        }
        if let spot = window.firstResponder as? KeyStop.Spot, let arrow = KeyArrow(rawValue: event.keyCode), spot.turn?(arrow, event.modifierFlags.contains(.option)) == true { return true }
        return Self.arrow(for: event).map { turn($0, in: window) } ?? false
    }

    /// Control-Tab goes to the next page of a window with pages in its toolbar, as in all tabs of the Mac.
    private func turnsPage(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard event.keyCode == 48, event.modifierFlags.contains(.control), event.modifierFlags.isDisjoint(with: [.command, .option]),
              let toolbar = window.toolbar, let chosen = toolbar.selectedItemIdentifier else { return false }
        let pages = toolbar.items.filter { $0.action != nil }
        guard let now = pages.firstIndex(where: { $0.itemIdentifier == chosen }) else { return false }
        let next = pages[(now + (event.modifierFlags.contains(.shift) ? -1 : 1) + pages.count) % pages.count]
        toolbar.selectedItemIdentifier = next.itemIdentifier
        return NSApplication.shared.sendAction(next.action!, to: next.target, from: next)
    }

    // MARK: From control to control

    /// - Returns: false if there is nowhere to go, or if the text at hand keeps Tab to itself.
    @discardableResult
    func go(_ step: Int, in window: NSWindow) -> Bool {
        if let text = window.firstResponder as? NSTextView, text.hasMarkedText() || (text.isEditable && !text.isFieldEditor && !(text is TabLeaves)) { return false }
        let stops = Self.stops(in: window)
        guard !stops.isEmpty else { return false }
        let now = Self.holder(in: window).flatMap { holder in stops.firstIndex { $0 === holder } ?? stops.lastIndex { holder.isDescendant(of: $0) } }
        // After the last one, the shooting window has its own keys back.
        if window === main, let now, !stops.indices.contains(now + step) {
            walked = nil
            return window.makeFirstResponder(nil)
        }
        let next = now.map { ($0 + step + stops.count) % stops.count } ?? (step > 0 ? 0 : stops.count - 1)
        return give(stops[next], in: window)
    }

    private func give(_ view: NSView, in window: NSWindow) -> Bool {
        guard window.makeFirstResponder(view) else { return false }
        walked = window
        // With a little of what is around it.
        view.scrollToVisible(view.bounds.insetBy(dx: -8, dy: -12))
        return true
    }

    /// The control with the focus. A text field lends it to the window's own editor.
    static func holder(in window: NSWindow) -> NSView? {
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor { return editor.delegate as? NSView }
        return window.firstResponder as? NSView
    }

    /// Everything that can take the focus, as one reads it: from the top, line by line, and one column or list after the other.
    /// A group of choices is one stop. The window's own order leaves out whatever SwiftUI has not told it about.
    static func stops(in window: NSWindow) -> [NSView] {
        guard let content = window.contentView else { return [] }
        var all = WalkPlace.inOrder(places(in: content))
        // The toolbar comes last. That of the shooting window has a key for everything in it.
        if window !== shared.main, let frame = content.superview {
            let own = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(window.standardWindowButton)
            all += WalkPlace.inOrder(frame.subviews.filter { $0 !== content }.flatMap(places)).filter { view in (view is KeyStop.Spot || view is NSControl) && !own.contains { $0 === view } }
        }
        if let rows = shared.rows, rows.window() === window { all.removeAll { $0 is NSPopUpButton } }
        // The words at both ends of a slider are buttons for the Mac. The arrow keys do the same.
        let sliders = all.filter { $0 is NSSlider }.map { $0.convert($0.bounds, to: nil) }
        all.removeAll { view in
            guard view is NSButton, !(view is NSPopUpButton) else { return false }
            let place = view.convert(view.bounds, to: nil)
            return sliders.contains { abs($0.midY - place.midY) < 6 && $0.insetBy(dx: -10, dy: 0).intersects(place) }
        }
        let holder = holder(in: window), spots = all.compactMap { $0 as? KeyStop.Spot }
        let groups = Dictionary(grouping: spots.filter { $0.group != nil }, by: \.group)
        return all.filter { view in
            // Some buttons take the focus by themselves as well.
            guard let spot = view as? KeyStop.Spot else { return !(view is NSColorWell || (view is NSButton && !(view is NSPopUpButton))) || !spots.contains { $0.stands(for: view) } }
            guard spot.group != nil, let group = groups[spot.group] else { return true }
            return spot === (group.first { $0 === holder } ?? group.first(where: \.isChosen) ?? group.first)
        }
    }

    /// Where the controls are. What scrolls counts as one place, with everything in it.
    private static func places(in view: NSView) -> [WalkPlace<NSView>] {
        guard !view.isHidden else { return [] }
        let isStop = takesFocus(view), frame = view.convert(view.bounds, to: nil)
        if isStop, view is NSControl, !(view is NSTableView) { return [WalkPlace(frame, [view])] }
        let inside = view.subviews.flatMap(places)
        if view is NSScrollView || view is NSTableView { return isStop || !inside.isEmpty ? [WalkPlace(frame, isStop ? [view] : [], inside)] : [] }
        return (isStop && (view.subviews.isEmpty || view is NSTextView) ? [WalkPlace(frame, [view])] : []) + inside
    }

    private static func takesFocus(_ view: NSView) -> Bool {
        guard view.acceptsFirstResponder, !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 0, view.bounds.height > 0 else { return false }
        if view is KeyStop.Spot { return true }
        if view is NSScroller { return false }
        if let text = view as? NSTextView { return text.isEditable && !text.isFieldEditor }
        if let field = view as? NSTextField { return field.isEditable && field.isEnabled }
        if let control = view as? NSControl { return control.isEnabled }
        return view.canBecomeKeyView
    }

    // MARK: Changing what has the focus

    private func turn(_ arrow: KeyArrow, in window: NSWindow) -> Bool {
        switch window.firstResponder {
        case let menu as NSPopUpButton:
            // It opens at what is chosen now, and there the arrows go on. SwiftUI fills a menu only when it opens, so nothing can be chosen before.
            menu.performClick(nil)
            return true
        case let segments as NSSegmentedControl where segments.trackingMode == .selectOne:
            var place = segments.selectedSegment + arrow.step
            while (0..<segments.segmentCount).contains(place), !segments.isEnabled(forSegment: place) { place += arrow.step }
            if (0..<segments.segmentCount).contains(place) {
                segments.selectedSegment = place
                segments.sendAction(segments.action, to: segments.target)
            }
            return true
        case let spot as KeyStop.Spot:
            guard let next = Self.neighbor(of: spot, arrow, in: window) else { return true }
            _ = give(next, in: window)
            // One of several, as with a row of radio buttons: what has the focus is what is chosen.
            if next.group != nil, next.follows { next.press() }
            return true
        default:
            return false
        }
    }

    /// The nearest button in this direction. Out of a group of choices lead only Tab and Shift-Tab.
    private static func neighbor(of spot: KeyStop.Spot, _ arrow: KeyArrow, in window: NSWindow) -> KeyStop.Spot? {
        var all: [KeyStop.Spot] = []
        func collect(_ view: NSView) {
            if let other = view as? KeyStop.Spot, other !== spot, other.group == spot.group, takesFocus(other) { all.append(other) }
            view.subviews.forEach(collect)
        }
        window.contentView.map(collect)
        let from = spot.convert(spot.bounds, to: nil)
        let places = all.map { $0.convert($0.bounds, to: nil) }
        return arrow.nearest(to: from, in: places).map { all[$0] }
    }
}

/// A part of a window with what is in it, to bring all into the order in which one reads. Measured from the bottom left.
struct WalkPlace<Thing> {
    let frame: CGRect
    let things: [Thing]
    let inside: [WalkPlace]

    init(_ frame: CGRect, _ things: [Thing], _ inside: [WalkPlace] = []) { (self.frame, self.things, self.inside) = (frame, things, inside) }

    static func inOrder(_ places: [WalkPlace]) -> [Thing] { sorted(places).flatMap { $0.things + inOrder($0.inside) } }

    /// Lines first. Where something reaches over several lines, columns, and then the lines of each.
    private static func sorted(_ places: [WalkPlace]) -> [WalkPlace] {
        guard places.count > 1 else { return places }
        for parts in [cut(places) { (-$0.maxY, -$0.minY) }, cut(places) { ($0.minX, $0.maxX) }] where parts.count > 1 { return parts.flatMap(sorted) }
        return places.sorted { ($0.frame.maxY, $1.frame.minX) > ($1.frame.maxY, $0.frame.minX) }
    }

    /// Apart where nothing lies across. A few points over each other do not count.
    private static func cut(_ places: [WalkPlace], _ ends: (CGRect) -> (CGFloat, CGFloat)) -> [[WalkPlace]] {
        let all = places.map { place in
            let (start, end) = ends(place.frame), spare = min((end - start) / 4, 6)
            return (start: start + spare, end: end - spare, place: place)
        }.sorted { $0.start < $1.start }
        var parts: [[WalkPlace]] = [], reach = -CGFloat.infinity
        for each in all {
            if each.start >= reach { parts.append([]) }
            parts[parts.count - 1].append(each.place)
            reach = max(reach, each.end)
        }
        return parts
    }
}

/// A text view that leaves Tab to the window.
protocol TabLeaves {}

/// By the number of its key.
enum KeyArrow: UInt16 {
    case left = 123, right, down, up

    var step: Int { self == .left || self == .up ? -1 : 1 }

    /// Which of the places lies next in this direction. What is in the same row or column goes before what is only closer.
    /// Sideways it goes on in the next row, as in a text. Places are measured from the bottom left, as in a window.
    func nearest(to from: CGRect, in places: [CGRect]) -> Int? {
        func isBeside(_ place: CGRect) -> Bool { place.minY < from.midY && place.maxY > from.midY }
        let indices = places.indices
        switch self {
        case .left, .right:
            let row = indices.filter { isBeside(places[$0]) && (self == .right ? places[$0].midX > from.midX : places[$0].midX < from.midX) }
            if let next = row.min(by: { abs(places[$0].midX - from.midX) < abs(places[$1].midX - from.midX) }) { return next }
            let others = indices.filter { !isBeside(places[$0]) && (self == .right ? places[$0].midY < from.midY : places[$0].midY > from.midY) }
            guard let line = others.min(by: { abs(places[$0].midY - from.midY) < abs(places[$1].midY - from.midY) }).map({ places[$0].midY }) else { return nil }
            let next = others.filter { abs(places[$0].midY - line) < 2 }
            return self == .right ? next.min { places[$0].midX < places[$1].midX } : next.max { places[$0].midX < places[$1].midX }
        case .up, .down:
            let others = indices.filter { !isBeside(places[$0]) && (self == .down ? places[$0].midY < from.midY : places[$0].midY > from.midY) }
            func distance(_ index: Int) -> CGFloat { abs(places[index].midY - from.midY) + abs(places[index].midX - from.midX) * 2 }
            return others.min { distance($0) < distance($1) }
        }
    }
}

/// Lies behind a button, so that Tab can find it, with the Mac's own ring around it. A click goes through it and leaves the focus where it was.
struct KeyStop: NSViewRepresentable {
    let isEnabled: Bool
    let corner: CGFloat
    var choice: KeyChoice?
    /// What the arrow keys do, and whether Option is held. False leaves them to go to the next button.
    var turn: ((KeyArrow, Bool) -> Bool)?
    /// VoiceOver goes along with the keys.
    var focused: () -> Void = {}
    let press: () -> Void

    final class Spot: NSView {
        var press: () -> Void = {}
        var isEnabled = true
        var corner: CGFloat = 6
        var group: String?
        var isChosen = false
        var follows = true
        var turn: ((KeyArrow, Bool) -> Bool)?
        var focused: () -> Void = {}

        // With the Mac's own Keyboard Navigation, the button itself takes the focus.
        override var acceptsFirstResponder: Bool { isEnabled && !NSApplication.shared.isFullKeyboardAccessEnabled }
        /// Only Tab leads here. A window that opens would start with it otherwise.
        override var canBecomeKeyView: Bool { false }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner).fill() }

        override func becomeFirstResponder() -> Bool {
            let isTaken = super.becomeFirstResponder()
            if isTaken { focused() }
            return isTaken
        }

        /// Whether the other view is the button in front of it.
        func stands(for view: NSView) -> Bool {
            let place = convert(bounds, to: nil), other = view.convert(view.bounds, to: nil)
            return place.insetBy(dx: -4, dy: -4).contains(CGPoint(x: other.midX, y: other.midY)) && (view is NSColorWell || place.width < other.width + 12)
        }

        override func keyDown(with event: NSEvent) {
            guard event.keyCode == 49, event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return super.keyDown(with: event) }
            if !event.isARepeat { press() }
        }
    }

    func makeNSView(context: Context) -> Spot {
        let spot = Spot()
        spot.focusRingType = .exterior
        spot.setAccessibilityElement(false)
        return spot
    }

    func updateNSView(_ spot: Spot, context: Context) {
        (spot.press, spot.turn, spot.focused, spot.corner) = (press, turn, focused, corner)
        (spot.group, spot.isChosen, spot.follows) = (choice?.group, choice?.isChosen ?? false, choice?.follows ?? true)
        guard spot.isEnabled != isEnabled else { return }
        spot.isEnabled = isEnabled
        if !isEnabled, spot.window?.firstResponder === spot { spot.window?.makeFirstResponder(nil) }
    }
}

/// Behind a control that goes through its own rows with Tab.
struct KeyRows: NSViewRepresentable {
    let step: (Int) -> Bool

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { KeyWalk.shared.rows = ({ [weak view] in view?.window }, step) }
}

// MARK: Buttons

/// One of several, of which one is always chosen. Tab goes to the chosen one, and the arrow keys choose another.
struct KeyChoice: Equatable {
    let group: String
    let isChosen: Bool
    /// Whether an arrow key chooses at once. Otherwise it only goes there, and Space chooses.
    let follows: Bool
}

private struct WalksKey: EnvironmentKey { static let defaultValue = false }
private struct KeyChoiceKey: EnvironmentKey { static let defaultValue: KeyChoice? = nil }

extension EnvironmentValues {
    /// Whether Tab goes to the buttons here.
    var walksByKeys: Bool {
        get { self[WalksKey.self] }
        set { self[WalksKey.self] = newValue }
    }
    fileprivate var keyChoice: KeyChoice? {
        get { self[KeyChoiceKey.self] }
        set { self[KeyChoiceKey.self] = newValue }
    }
}

extension View {
    /// For a window, a sheet or a panel: Tab goes to its buttons too.
    /// A sidebar inside needs `.disclosureGroupStyle(.automatic)`, because its headings are such groups and belong to the arrow keys of the list.
    func walksByKeys() -> some View { buttonStyle(.keyed(.automatic)).disclosureGroupStyle(KeyedDisclosure()).environment(\.walksByKeys, true) }

    /// For a button that is one of several, of which one is always chosen.
    /// - Parameter follows: false where trying one after the other would do too much, as with settings of the camera.
    func keyChoice(_ group: String, isChosen: Bool, follows: Bool = true) -> some View { environment(\.keyChoice, KeyChoice(group: group, isChosen: isChosen, follows: follows)) }

    /// For a color picker. The Mac gives it no ring.
    func colorByKeys() -> some View {
        pressedByKeys(corner: 8) {
            guard let window = NSApplication.shared.keyWindow, let spot = window.firstResponder as? KeyStop.Spot else { return }
            func well(in view: NSView) -> NSColorWell? { (view as? NSColorWell).flatMap { spot.stands(for: $0) ? $0 : nil } ?? view.subviews.lazy.compactMap(well).first }
            window.contentView.flatMap(well)?.activate(true)
            NSColorPanel.shared.makeKeyAndOrderFront(nil)
        }
    }

    /// For what is pressed like a button and is none: Tab goes to it, and Space presses it.
    func pressedByKeys(corner: CGFloat = 6, turn: ((KeyArrow, Bool) -> Bool)? = nil, press: @escaping () -> Void) -> some View {
        modifier(PressedByKeys(corner: corner, turn: turn, press: press))
    }
}

private struct PressedByKeys: ViewModifier {
    let corner: CGFloat
    let turn: ((KeyArrow, Bool) -> Bool)?
    let press: () -> Void
    @Environment(\.walksByKeys) private var walks
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.keyChoice) private var choice
    @AccessibilityFocusState private var isRead: Bool

    func body(content: Content) -> some View {
        if walks {
            content.accessibilityFocused($isRead)
                .background { KeyStop(isEnabled: isEnabled, corner: corner, choice: choice, turn: turn, focused: { isRead = true }, press: press) }
        } else {
            content
        }
    }
}

/// The arrow with its words is what Tab goes to. The rest is the Mac's own look.
private struct KeyedDisclosure: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        DisclosureGroup(isExpanded: configuration.$isExpanded) { configuration.content } label: {
            configuration.label.pressedByKeys { withAnimation { configuration.isExpanded.toggle() } }
        }
        .disclosureGroupStyle(.automatic)
    }
}

/// A style of the Mac, for a button that Tab can go to. Small ones can be touched a little beside them too.
struct KeyedButtonStyle<Look: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let look: Look
    let corner: CGFloat

    func makeBody(configuration: Configuration) -> some View { Keyed(configuration: configuration, look: look, corner: corner) }

    private struct Keyed: View {
        let configuration: PrimitiveButtonStyleConfiguration
        let look: Look
        let corner: CGFloat
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            button
                .background { if isEnabled { TouchPlate(press: configuration.trigger).padding(.horizontal, -TouchReach.most.width).padding(.vertical, -TouchReach.most.height) } }
                .pressedByKeys(corner: corner, press: configuration.trigger)
        }

        /// VoiceOver finds a borderless button without its name once another view lies behind it, unless it is an element by itself before that.
        @ViewBuilder private var button: some View {
            if Look.self == BorderlessButtonStyle.self {
                Button(configuration).buttonStyle(look).accessibilityElement(children: .combine)
            } else {
                Button(configuration).buttonStyle(look)
            }
        }
    }
}

/// As large as Apple's guidelines ask for on the Mac, where the button is smaller. Only a little beside it, so that it stays off the next one.
struct TouchReach: Shape {
    static let side: CGFloat = 28
    static let most = CGSize(width: 4, height: 5)

    func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: -min(max(Self.side - rect.width, 0) / 2, Self.most.width), dy: -min(max(Self.side - rect.height, 0) / 2, Self.most.height))) }
}

/// Presses the button in front of it when someone touches or clicks just beside it. No gesture, because VoiceOver would find that as a button without a name.
private struct TouchPlate: NSViewRepresentable {
    let press: () -> Void

    final class Plate: NSView {
        var press: () -> Void = {}

        private func reaches(_ point: NSPoint) -> Bool { TouchReach().path(in: bounds.insetBy(dx: TouchReach.most.width, dy: TouchReach.most.height)).contains(point) }
        override func hitTest(_ point: NSPoint) -> NSView? { reaches(convert(point, from: superview)) ? self : nil }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { if reaches(convert(event.locationInWindow, from: nil)) { press() } }
    }

    func makeNSView(context: Context) -> Plate {
        let plate = Plate()
        plate.setAccessibilityElement(false)
        return plate
    }

    func updateNSView(_ plate: Plate, context: Context) { plate.press = press }
}

extension PrimitiveButtonStyle {
    /// - Parameter corner: of the ring that shows the focus.
    static func keyed<Look: PrimitiveButtonStyle>(_ look: Look, corner: CGFloat = 6) -> KeyedButtonStyle<Look> where Self == KeyedButtonStyle<Look> {
        KeyedButtonStyle(look: look, corner: corner)
    }
}
