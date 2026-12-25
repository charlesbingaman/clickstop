import AppKit
import Shortcuts
import SwiftUI

/// A place of the window that stays as it was while another one is shown, and is back at once. Built anew, the library takes a
/// third of a second in which nothing moves. Meanwhile it is hidden as AppKit hides a view: it draws nothing, gets no keys, no
/// clicks and no scrolling, has no cursor in it, and VoiceOver does not find it.
///
/// The content is asked for once, so it has to watch by itself what it shows. Given anew with each change around it, all of it
/// would be drawn twice.
struct KeptPlace<Content: View>: NSViewRepresentable {
    let isShown: Bool
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> PlaceHolder { PlaceHolder(AnyView(content())) }
    func updateNSView(_ holder: PlaceHolder, context: Context) { holder.show(isShown, in: context.environment) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PlaceHolder, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

final class PlaceHolder: NSView {
    private let content: AnyView
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private var surroundings: Surroundings?
    /// Built ahead of time, and not laid out yet.
    private var isUnseen = false { didSet { if isUnseen { Task { layOutUnseen() } } } }

    /// What a view may want to know of the window and the Mac.
    private struct Surroundings: Equatable {
        let scheme: ColorScheme, contrast: ColorSchemeContrast, state: ControlActiveState, scale: CGFloat
        let movesLess: Bool, isOpaque: Bool, isEnabled: Bool, size: DynamicTypeSize, direction: LayoutDirection, locale: Locale
        let keys: [KeyCommand: [Shortcut]]
        /// Without the first, VoiceOver finds nothing in the view. It can be turned on at any time.
        let isAssisted: Bool, hasVoiceOver: Bool, hasSwitches: Bool, needsShapes: Bool, isInverted: Bool, weight: LegibilityWeight?
        /// The window has it only once it is on screen.
        let undo: ObjectIdentifier?

        init(_ now: EnvironmentValues) {
            (scheme, contrast, state, scale) = (now.colorScheme, now.colorSchemeContrast, now.controlActiveState, now.displayScale)
            (movesLess, isOpaque, isEnabled) = (now.accessibilityReduceMotion, now.accessibilityReduceTransparency, now.isEnabled)
            (size, direction, locale, keys) = (now.dynamicTypeSize, now.layoutDirection, now.locale, now.keys.changes)
            (isAssisted, hasVoiceOver, hasSwitches) = (now.accessibilityEnabled, now.accessibilityVoiceOverEnabled, now.accessibilitySwitchControlEnabled)
            (needsShapes, isInverted, weight) = (now.accessibilityDifferentiateWithoutColor, now.accessibilityInvertColors, now.legibilityWeight)
            undo = now.undoManager.map(ObjectIdentifier.init)
        }
    }

    init(_ content: AnyView) {
        self.content = content
        super.init(frame: .zero)
        // The window's size is not its business.
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ isShown: Bool, in environment: EnvironmentValues) {
        let new = Surroundings(environment)
        if surroundings == nil { isUnseen = !isShown }
        // What changes while it is hidden waits until it is shown.
        if surroundings == nil || (isShown && surroundings != new) {
            surroundings = new
            host.rootView = AnyView(content.environment(\.self, environment))
        }
        if isHidden == isShown { isHidden = !isShown }
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        // It gets its size only after it was made.
        if isUnseen { Task { layOutUnseen() } }
    }

    /// Nothing that is hidden gets a layout, which is most of the work when it is shown for the first time.
    private func layOutUnseen() {
        guard isUnseen, isHidden, window != nil, !bounds.isEmpty else { return }
        isUnseen = false
        alphaValue = 0
        isHidden = false
        layoutSubtreeIfNeeded()
        isHidden = true
        alphaValue = 1
    }
}

/// Tells when a view comes on screen, also one that was built before and only hidden. Nothing hidden can take the focus, and
/// SwiftUI does not say when it is shown.
struct WhenShown: NSViewRepresentable {
    let shown: () -> Void

    final class Watcher: NSView {
        var shown: (() -> Void)?

        override func viewDidMoveToWindow() { tell() }
        override func viewDidUnhide() { tell() }
        private func tell() { Task { if window != nil, !isHiddenOrHasHiddenAncestor { shown?() } } }
    }

    func makeNSView(context: Context) -> Watcher {
        let view = Watcher()
        view.shown = shown
        return view
    }

    func updateNSView(_ view: Watcher, context: Context) { view.shown = shown }
}
