import AppKit
import Library
import Shoots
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
    let picture: Picture?
    /// Every pixel. Until it is there, the smaller picture is enlarged.
    let full: Picture?
    /// The full size, known before the picture is.
    let size: CGSize?
    let zoom: ZoomState
    var focusAreas: [PhotoFacts.Area] = []
    /// Places to look at, each in a ring.
    var outlined: [PhotoFacts.Area] = []
    var sketch = Sketch()
    /// Draws instead of zooming and moving. Pinching and scrolling go on as before.
    var pen: Pen?
    /// A finished line. False if it could not be kept.
    var onDraw: (Sketch.Line) -> Bool = { _ in false }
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
        view.onDraw = onDraw
        view.show(picture, full, size, focusAreas)
        view.outline(outlined)
        view.show(sketch, pen)
    }
}

final class PhotoCanvasView: NSView {
    fileprivate var onClick: (() -> Void)?
    fileprivate var onSwipe: (Int) -> Void = { _ in }
    fileprivate var onDraw: (Sketch.Line) -> Bool = { _ in false }

    private let zoom: ZoomState
    private let photo = CALayer()
    private let focus = CAShapeLayer()
    /// Dark under light, so that the outline is seen on any photo.
    private let outlines = [CAShapeLayer(), CAShapeLayer()]
    private var outlined: [PhotoFacts.Area] = []
    private var picture: Picture?
    private var full: Picture?
    private var size = CGSize.zero
    private var areas: [PhotoFacts.Area] = []
    private var monitor: Any?
    /// How far a swipe has gone, and whether it has turned the page already.
    private var swipe: CGFloat = 0
    private var hasSwiped = false
    /// The drawing, and above it the line that is being drawn.
    private let ink = CALayer()
    private let wet = CALayer()
    private var sketch = Sketch()
    private var pen: Pen?
    private var stroke: Sketch.Line?
    private var isStroking = false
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
        for (line, look) in zip(outlines, [(NSColor.black.withAlphaComponent(0.55), 4.0), (NSColor.white, 2.0)]) {
            line.fillColor = nil
            (line.strokeColor, line.lineWidth) = (look.0.cgColor, look.1)
            layer?.addSublayer(line)
        }
        layer?.addSublayer(ink)
        layer?.addSublayer(wet)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    fileprivate func show(_ picture: Picture?, _ full: Picture?, _ size: CGSize?, _ areas: [PhotoFacts.Area]) {
        let new = size ?? full?.size ?? picture?.size ?? .zero
        guard picture != self.picture || full != self.full || new != self.size || areas != self.areas else { return }
        (self.picture, self.full, self.size, self.areas) = (picture, full, new, areas)
        arrange()
    }

    fileprivate func show(_ sketch: Sketch, _ pen: Pen?) {
        if pen != self.pen {
            self.pen = pen
            if pen == nil, isStroking { (stroke, isStroking) = (nil, false) }
            window?.invalidateCursorRects(for: self)
        }
        if sketch != self.sketch {
            self.sketch = sketch
            // The finished line is part of the drawing now.
            if !isStroking { stroke = nil }
            quietly { dryInk(); wetInk() }
        }
    }

    fileprivate func outline(_ areas: [PhotoFacts.Area]) {
        guard areas != outlined else { return }
        outlined = areas
        arrange()
    }

    private func dryInk() { ink.sublayers = sketch.lines.flatMap { $0.layers(in: ink.bounds.size) } }
    private func wetInk() { wet.sublayers = stroke?.layers(in: wet.bounds.size) }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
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
        let surface = shown?.surface
        if photo.contents as AnyObject? !== surface { photo.contents = surface }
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
        let isResized = ink.bounds.size != photo.frame.size
        ink.frame = photo.frame
        wet.frame = photo.frame
        if isResized { dryInk(); wetInk() }
        focus.frame = bounds
        focus.path = path
        focus.contentsScale = scale
        let rings = CGMutablePath()
        for area in outlined {
            // Around the place and never across it, and large enough to find on the whole photo.
            let ring = CGRect(x: place.minX + area.x * place.width, y: place.minY + area.y * place.height, width: area.width * place.width, height: area.height * place.height)
                .insetBy(dx: -8, dy: -8)
            let wide = ring.insetBy(dx: min((ring.width - 28) / 2, 0), dy: min((ring.height - 28) / 2, 0))
            rings.addRoundedRect(in: wide, cornerWidth: min(8, wide.width / 2), cornerHeight: min(8, wide.height / 2))
        }
        for line in outlines { (line.frame, line.path, line.contentsScale) = (bounds, rings, scale) }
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
        let point = convert(event.locationInWindow, from: nil)
        if let pen, size.width > 0 {
            // As thick on screen at any zoom, but never too thin to see on the whole photo.
            let width = min(max(4 / max(place.width, place.height), 0.0012), 0.01), start = spot(point)
            stroke = Sketch.Line(pen.tool, pen.color, width: width, points: [.init(x: start.x, y: start.y)])
            isStroking = true
            return
        }
        pressed = point
        last = pressed
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if pen != nil { addCursorRect(bounds, cursor: .crosshair) }
    }

    /// A pen follows the pointer. An arrow and a circle go from where it was pressed to where it is now;
    /// Shift keeps an arrow straight and a circle round.
    private func draw(to point: NSPoint, isEven: Bool) {
        guard var line = stroke, let first = line.points.first, let last = line.points.last else { return }
        let place = self.place
        func seen(_ spot: Sketch.Point) -> CGPoint { CGPoint(x: place.minX + spot.x * place.width, y: place.minY + spot.y * place.height) }
        var target = point
        if line.tool == .pen {
            guard hypot(point.x - seen(last).x, point.y - seen(last).y) >= 2 else { return }
        } else if isEven {
            let start = seen(first), (across, down) = (point.x - start.x, point.y - start.y)
            if line.tool == .circle {
                let side = max(abs(across), abs(down))
                target = CGPoint(x: start.x + (across < 0 ? -side : side), y: start.y + (down < 0 ? -side : side))
            } else {
                let turn = (atan2(down, across) / (.pi / 4)).rounded() * .pi / 4, length = hypot(across, down)
                target = CGPoint(x: start.x + cos(turn) * length, y: start.y + sin(turn) * length)
            }
        }
        let spot = spot(target), new = Sketch.Point(x: spot.x, y: spot.y)
        if line.tool == .pen { line.points.append(new) } else { line.points = [first, new] }
        stroke = line
        quietly(wetInk)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isStroking { return draw(to: point, isEven: event.modifierFlags.contains(.shift)) }
        guard let last else { return }
        if zoom.level != nil { move(by: CGSize(width: point.x - last.x, height: point.y - last.y)) }
        self.last = point
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isStroking {
            isStroking = false
            if let stroke, stroke.isLarge(width: place.width, height: place.height), onDraw(stroke) { return }
            stroke = nil
            quietly(wetInk)
            return
        }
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
