import AppKit
import SwiftUI

/// The card of the tour, and a ring around what it speaks of. Both float over the shooting window and never take the keyboard,
/// so that every key does what it always does.
@MainActor
final class TourPanels {
    /// What the ring is around, measured from the window's upper left.
    @MainActor
    final class Ring: ObservableObject {
        @Published var frame: CGRect?
    }

    private static let margin: CGFloat = 18

    private var card: CardPanel?
    private var host: NSView?
    private var veil: NSPanel?
    private let ring = Ring()
    private weak var window: NSWindow?
    /// Someone has dragged the card, and it stays there.
    private var isPlacedByHand = false
    /// Where the card is, from the window's lower left.
    private var place = CGPoint.zero

    func close() {
        for panel in [card, veil].compactMap({ $0 }) {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
        (card, host, veil, ring.frame, isPlacedByHand) = (nil, nil, nil, nil, false)
    }

    /// - Parameters:
    ///   - spot: what to draw the ring around, measured from the window's lower left.
    ///   - picture: the live view, if it is there.
    ///   - isNew: whether another step has begun, which may need the card elsewhere.
    func show(_ tour: TourGuide, _ settings: ScreenSettings, on window: NSWindow, spot: CGRect?, picture: CGRect?, isPhotoOpen: Bool, isNew: Bool) {
        if self.window !== window { close() }
        self.window = window
        let veil = self.veil ?? makeVeil(on: window)
        if veil.frame != window.frame { veil.setFrame(window.frame, display: true) }
        let shown = spot.map { CGRect(x: $0.minX, y: window.frame.height - $0.maxY, width: $0.width, height: $0.height) }
        if ring.frame != shown { ring.frame = shown }

        let isFirst = card == nil
        let card = self.card ?? makeCard(tour, settings, on: window)
        guard let host else { return }
        card.appearance = window.effectiveAppearance
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        if isPlacedByHand {
            // It keeps its upper edge, where its words begin.
            place = CGPoint(x: card.frame.minX - window.frame.minX, y: card.frame.maxY - window.frame.minY - size.height)
        } else {
            let others = obstacles(in: window), now = CGRect(origin: place, size: size)
            // It does not wander while someone reads, unless something else needs the place.
            if isNew || isFirst || others.contains(where: now.intersects) {
                place = Self.place(for: size, spot: spot, picture: picture, isPhotoOpen: isPhotoOpen, room: window.contentLayoutRect, others: others)
            } else {
                place = CGPoint(x: place.x, y: card.frame.maxY - window.frame.minY - size.height)
            }
        }
        let new = CGRect(origin: CGPoint(x: window.frame.minX + place.x, y: window.frame.minY + place.y), size: size)
        guard abs(new.minX - card.frame.minX) > 0.5 || abs(new.minY - card.frame.minY) > 0.5 || abs(new.width - card.frame.width) > 0.5 || abs(new.height - card.frame.height) > 0.5 else { return }
        if isFirst || !isNew || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            card.setFrame(new, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                card.animator().setFrame(new, display: true)
            }
        }
    }

    /// Popovers and sheets, from the window's lower left. The card must not lie on them.
    private func obstacles(in window: NSWindow) -> [CGRect] {
        ((window.childWindows ?? []) + [window.attachedSheet].compactMap { $0 }).filter { $0 !== card && $0 !== veil && $0.isVisible }.map {
            $0.frame.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
        }
    }

    /// Beside what it speaks of, or in a corner of the picture, where the least is hidden.
    static func place(for size: CGSize, spot: CGRect?, picture: CGRect?, isPhotoOpen: Bool, room: CGRect, others: [CGRect]) -> CGPoint {
        let inside = room.insetBy(dx: margin, dy: margin)
        func held(_ point: CGPoint) -> CGPoint {
            CGPoint(x: min(max(point.x, inside.minX), max(inside.maxX - size.width, inside.minX)), y: min(max(point.y, inside.minY), max(inside.maxY - size.height, inside.minY)))
        }
        var places: [CGPoint] = []
        // A control in the toolbar opens something right below it, and around the whole picture there is no room.
        let isSmall = spot.map { $0.maxY <= room.maxY + 1 && $0.width < room.width * 0.4 } ?? false
        if isSmall, let spot {
            places.append(held(CGPoint(x: spot.minX - margin - size.width, y: spot.midY - size.height / 2)))
            places.append(held(CGPoint(x: spot.maxX + margin, y: spot.midY - size.height / 2)))
        }
        let area = (picture ?? room).insetBy(dx: margin, dy: margin)
        // The way back to the live view is at the upper left of a photo.
        let top = area.maxY - size.height - (isPhotoOpen ? 60 : 0)
        places += [CGPoint(x: area.minX, y: top), CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX - size.width - 60, y: top), CGPoint(x: area.maxX - size.width, y: area.minY)].map(held)
        let hidden = others + (isSmall ? [spot].compactMap { $0 } : [])
        return places.first { place in !hidden.contains { $0.insetBy(dx: -6, dy: -6).intersects(CGRect(origin: place, size: size)) } } ?? places[0]
    }

    // MARK: Making them

    private func makeVeil(on window: NSWindow) -> NSPanel {
        let panel = NSPanel(contentRect: window.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow, panel.ignoresMouseEvents) = (false, .clear, false, true)
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.setAccessibilityElement(false)
        let view = NSHostingView(rootView: TourRing(ring: ring))
        view.sizingOptions = []
        panel.contentView = view
        window.addChildWindow(panel, ordered: .above)
        veil = panel
        return panel
    }

    private func makeCard(_ tour: TourGuide, _ settings: ScreenSettings, on window: NSWindow) -> NSPanel {
        let panel = CardPanel(contentRect: CGRect(x: 0, y: 0, width: TourCard.width, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow) = (false, .clear, true)
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.title = "Guided Tour"
        let ground = NSVisualEffectView()
        (ground.material, ground.blendingMode, ground.state) = (.popover, .behindWindow, .active)
        ground.maskImage = Self.mask(TourCard.corner)
        let view = CardView(rootView: TourCard(tour: tour, settings: settings) { [weak self] in self?.isPlacedByHand = true })
        view.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: ground.topAnchor), view.leadingAnchor.constraint(equalTo: ground.leadingAnchor), view.trailingAnchor.constraint(equalTo: ground.trailingAnchor),
        ])
        panel.contentView = ground
        window.addChildWindow(panel, ordered: .above)
        (card, host) = (panel, view)
        return panel
    }

    /// Round corners that the shadow follows too.
    private static func mask(_ corner: CGFloat) -> NSImage {
        let side = corner * 2 + 1
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: corner, left: corner, bottom: corner, right: corner)
        image.resizingMode = .stretch
        return image
    }
}

private final class CardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Its buttons work with the first click, although the window never becomes the active one.
private final class CardView: NSHostingView<TourCard> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Below the words of the card. Drags the whole card.
struct CardHandle: NSViewRepresentable {
    let moved: () -> Void

    final class Handle: NSView {
        var moved: () -> Void = {}

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            let before = window.frame.origin
            window.performDrag(with: event)
            if window.frame.origin != before { moved() }
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }

    func makeNSView(context: Context) -> Handle {
        let view = Handle()
        view.moved = moved
        return view
    }

    func updateNSView(_ view: Handle, context: Context) { view.moved = moved }
}

/// Glides from one control to the next, so that the eye finds it.
private struct TourRing: View {
    @ObservedObject var ring: TourPanels.Ring
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        GeometryReader { _ in
            if let frame = ring.frame {
                let room = frame.insetBy(dx: -5, dy: -5), corner = min(room.height / 2, 17)
                RoundedRectangle(cornerRadius: corner)
                    .strokeBorder(Color.white.opacity(0.9), lineWidth: 1)
                    .padding(-1)
                    .overlay { RoundedRectangle(cornerRadius: corner).strokeBorder(.tint, lineWidth: 3) }
                    .shadow(color: .black.opacity(0.35), radius: 3)
                    .frame(width: room.width, height: room.height)
                    .offset(x: room.minX, y: room.minY)
                    .transition(.opacity)
            }
        }
        .animation(isCalm ? nil : .smooth(duration: 0.45), value: ring.frame)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
