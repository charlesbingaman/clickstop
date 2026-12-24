import AppKit
import Library
import SwiftUI

/// How closely photos are looked at. It stays the same from one photo to the next, and every photo
/// on screen shares it, so that the same spot can be compared.
@MainActor
final class ZoomState: ObservableObject {
    /// Photo pixels per screen pixel: 1 is 100 percent. Nil shows the whole photo.
    @Published private(set) var isZoomed = false
    @Published private(set) var percent: Int?
    private(set) var level: CGFloat? {
        didSet {
            if isZoomed != (level != nil) { isZoomed = level != nil }
            let shown = level.map { Int(($0 * 100).rounded()) }
            if percent != shown { percent = shown }
        }
    }
    /// The spot in the middle of the view, in parts of the photo.
    private(set) var center = CGPoint(x: 0.5, y: 0.5)
    fileprivate let views = NSHashTable<PhotoCanvasView>.weakObjects()

    static let range: ClosedRange<CGFloat> = 0.1...8

    func zoom(to level: CGFloat?, at place: CGPoint? = nil) {
        self.level = level.map { min(max($0, Self.range.lowerBound), Self.range.upperBound) }
        if let place { center = place }
        change()
    }

    /// Between the whole photo and 100 percent.
    func toggle(at place: CGPoint? = nil) { zoom(to: level == nil ? 1 : nil, at: place) }

    func look(at place: CGPoint) {
        center = place
        change()
    }

    /// Moves the photos with a finger on something above them.
    func drag(by travel: CGSize) {
        if level != nil { views.allObjects.first { $0.window != nil }?.move(by: travel) }
    }

    private func change() { views.allObjects.forEach { $0.arrange() } }
}

/// One photo, drawn by the graphics card. Changing the picture, zooming and moving around never redraw it.
struct PhotoCanvas: NSViewRepresentable {
    /// Shows the whole photo.
    let picture: CGImage?
    /// Every pixel. Until it is there, the smaller picture is enlarged.
    let full: CGImage?
    /// The full size, known before the picture is.
    let size: CGSize?
    let zoom: ZoomState
    var focusAreas: [PhotoFacts.Area] = []
    var onClick: (() -> Void)?
    /// A swipe to the next photo (1) or the previous one (-1), while the whole photo shows.
    var onSwipe: (Int) -> Void = { _ in }

    func makeNSView(context: Context) -> PhotoCanvasView {
        let view = PhotoCanvasView(zoom: zoom)
        zoom.views.add(view)
        return view
    }

    func updateNSView(_ view: PhotoCanvasView, context: Context) {
        view.onClick = onClick
        view.onSwipe = onSwipe
        view.show(picture, full, size, focusAreas)
    }
}

final class PhotoCanvasView: NSView {
    fileprivate var onClick: (() -> Void)?
    fileprivate var onSwipe: (Int) -> Void = { _ in }

    private let zoom: ZoomState
    private let photo = CALayer()
    private let focus = CAShapeLayer()
    private var picture: CGImage?
    private var full: CGImage?
    private var size = CGSize.zero
    private var areas: [PhotoFacts.Area] = []
    private var monitor: Any?
    /// How far a swipe has gone, and whether it has turned the page already.
    private var swipe: CGFloat = 0
    private var hasSwiped = false
    private var pressed: NSPoint?
    private var last: NSPoint?

    init(zoom: ZoomState) {
        self.zoom = zoom
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        photo.contentsGravity = .resize
        photo.minificationFilter = .linear
        focus.fillColor = nil
        focus.strokeColor = NSColor.systemGreen.cgColor
        focus.lineWidth = 1.5
        layer?.addSublayer(photo)
        layer?.addSublayer(focus)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    fileprivate func show(_ picture: CGImage?, _ full: CGImage?, _ size: CGSize?, _ areas: [PhotoFacts.Area]) {
        let new = size ?? full.map { CGSize(width: $0.width, height: $0.height) } ?? picture.map { CGSize(width: $0.width, height: $0.height) } ?? .zero
        guard picture !== self.picture || full !== self.full || new != self.size || areas != self.areas else { return }
        (self.picture, self.full, self.size, self.areas) = (picture, full, new, areas)
        arrange()
    }

    override func layout() {
        super.layout()
        arrange()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        arrange()
    }

    /// The whole photo, in points for each of its pixels.
    private var fitting: CGFloat {
        size.width > 0 && size.height > 0 ? min(bounds.width / size.width, bounds.height / size.height) : 1
    }

    /// Where the photo is, in this view.
    private var place: CGRect {
        let scale = zoom.level.map { $0 / (window?.backingScaleFactor ?? 2) } ?? fitting
        let (width, height) = (size.width * scale, size.height * scale)
        func start(_ length: CGFloat, _ room: CGFloat, _ center: CGFloat) -> CGFloat {
            // A photo smaller than the view sits in its middle. A larger one never shows a gap at its edge.
            length <= room ? (room - length) / 2 : min(max(room / 2 - center * length, room - length), 0)
        }
        return CGRect(x: start(width, bounds.width, zoom.level == nil ? 0.5 : zoom.center.x),
                      y: start(height, bounds.height, zoom.level == nil ? 0.5 : zoom.center.y), width: width, height: height)
    }

    fileprivate func arrange() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // The full picture is only for looking closely: shrinking it on the graphics card would make fine patterns shimmer.
        let shown = zoom.level == nil ? picture ?? full : full ?? picture
        if photo.contents as AnyObject? !== shown { photo.contents = shown }
        let scale = window?.backingScaleFactor ?? 2
        // On whole pixels, so that 100 percent is not softened.
        let place = self.place
        photo.frame = CGRect(x: (place.minX * scale).rounded() / scale, y: (place.minY * scale).rounded() / scale, width: place.width, height: place.height)
        photo.magnificationFilter = (zoom.level ?? 0) >= 2 ? .nearest : .linear
        let path = CGMutablePath()
        for area in areas {
            path.addRect(CGRect(x: place.minX + area.x * place.width, y: place.minY + area.y * place.height,
                                width: area.width * place.width, height: area.height * place.height))
        }
        focus.frame = bounds
        focus.path = path
        focus.contentsScale = scale
    }

    /// A place in this view, in parts of the photo.
    private func spot(_ point: NSPoint) -> CGPoint {
        let place = self.place
        guard place.width > 0, place.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: min(max((point.x - place.minX) / place.width, 0), 1), y: min(max((point.y - place.minY) / place.height, 0), 1))
    }

    fileprivate func move(by travel: CGSize) {
        let place = self.place
        guard place.width > 0, place.height > 0 else { return }
        // From where the photo really is, so that pushing against its edge does not have to be undone.
        let middle = CGPoint(x: (bounds.midX - place.minX) / place.width, y: (bounds.midY - place.minY) / place.height)
        zoom.look(at: CGPoint(x: min(max(middle.x - travel.width / place.width, 0), 1), y: min(max(middle.y - travel.height / place.height, 0), 1)))
    }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        pressed = convert(event.locationInWindow, from: nil)
        last = pressed
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let last else { return }
        if zoom.level != nil { move(by: CGSize(width: point.x - last.x, height: point.y - last.y)) }
        self.last = point
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let pressed else { return }
        self.pressed = nil
        let travel = CGSize(width: point.x - pressed.x, height: point.y - pressed.y)
        if hypot(travel.width, travel.height) < 4 {
            if let onClick { onClick() } else { zoom.toggle(at: spot(point)) }
        } else if zoom.level == nil, abs(travel.width) > 50, abs(travel.width) > 1.5 * abs(travel.height) {
            onSwipe(travel.width < 0 ? 1 : -1)
        }
    }

    // MARK: Scrolling and pinching

    /// Buttons over the photo would keep these events for themselves, so they are taken before they get there.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard window != nil else { return }
        arrange()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify, .smartMagnify]) { [weak self] event in
            MainActor.assumeIsolated { self?.take(event) ?? false } ? nil : event
        }
    }

    private func take(_ event: NSEvent) -> Bool {
        guard event.window === window, window?.attachedSheet == nil, !isHiddenOrHasHiddenAncestor else { return false }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), size.width > 0 else { return false }
        switch event.type {
        case .magnify:
            let now = zoom.level ?? fitting * (window?.backingScaleFactor ?? 2)
            let next = now * (1 + event.magnification)
            let isWhole = next <= fitting * (window?.backingScaleFactor ?? 2)
            guard !isWhole else { zoom.zoom(to: nil); return true }
            // The spot under the fingers stays under them.
            let spot = spot(point)
            let scale = next / (window?.backingScaleFactor ?? 2)
            zoom.zoom(to: next, at: CGPoint(x: spot.x + (bounds.midX - point.x) / (size.width * scale),
                                            y: spot.y + (bounds.midY - point.y) / (size.height * scale)))
        case .smartMagnify:
            zoom.toggle(at: spot(point))
        default:
            if zoom.level != nil {
                move(by: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            } else {
                return turn(event)
            }
        }
        return true
    }

    /// Two fingers sideways go to the next photo, once for each swipe.
    private func turn(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }
        if event.phase == .began { (swipe, hasSwiped) = (0, false) }
        guard event.momentumPhase.isEmpty, !hasSwiped else { return true }
        swipe += event.scrollingDeltaX
        if abs(swipe) > 40 {
            hasSwiped = true
            onSwipe(swipe < 0 ? 1 : -1)
        }
        return true
    }
}
