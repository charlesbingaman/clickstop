import AppKit
import Library
import LiveTools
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
    /// The spot in the middle of the view, in parts of the photo as it is turned on screen.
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
    var room = ClearRoom()
    /// Everything else here counts in the photo as it is in its file.
    var turn = LiveTurn.none
    var focusAreas: [PhotoFacts.Area] = []
    /// Places to look at, each in a ring.
    var outlined: [PhotoFacts.Area] = []
    /// Lies on the photo and goes where it goes.
    var paint: Picture?
    var guides: PhotoGuides?
    /// Told the color under the pointer. Nil asks for nothing.
    var pointed: PointedColor?
    /// Where the light is read all the time. Nil while no one looks at the numbers.
    var spots: MeterSpots?
    /// A new measuring point. Tells which one it became, to be moved on with the same drag.
    var onPlace: (CGPoint) -> Int? = { _ in nil }
    var onMove: (Int, CGPoint) -> Void = { _, _ in }
    var sketch = Sketch()
    /// Draws instead of zooming and moving. Pinching and scrolling go on as before.
    var pen: Pen?
    /// A finished line. False if it could not be kept.
    var onDraw: (Sketch.Line) -> Bool = { _ in false }
    /// Takes the place on the photo that is clicked next.
    var onPick: ((CGPoint) -> Void)?
    var onClick: (() -> Void)?
    /// A swipe to the next photo (1) or the previous one (-1), while the whole photo shows.
    var onSwipe: (Int) -> Void = { _ in }
    /// Takes scrolling and pinching, as how much larger something becomes, instead of zooming and turning pages.
    var onWheel: ((Double) -> Void)?

    func makeNSView(context: Context) -> PhotoCanvasView {
        let view = PhotoCanvasView(zoom: zoom)
        zoom.views.add(view)
        return view
    }

    func updateNSView(_ view: PhotoCanvasView, context: Context) {
        view.onClick = onClick
        view.onSwipe = onSwipe
        view.onDraw = onDraw
        view.onWheel = onWheel
        view.pick(onPick)
        view.onPlace = onPlace
        view.onMove = onMove
        view.keepClear(room)
        view.show(picture, full, size, focusAreas, turn)
        view.outline(outlined)
        view.show(sketch, pen)
        view.lay(paint, guides)
        view.watch(pointed)
        view.mark(spots)
    }
}

final class PhotoCanvasView: NSView {
    fileprivate var onClick: (() -> Void)?
    fileprivate var onSwipe: (Int) -> Void = { _ in }
    fileprivate var onDraw: (Sketch.Line) -> Bool = { _ in false }
    fileprivate var onWheel: ((Double) -> Void)?
    private var onPick: ((CGPoint) -> Void)?
    fileprivate var onPlace: (CGPoint) -> Int? = { _ in nil }
    fileprivate var onMove: (Int, CGPoint) -> Void = { _, _ in }

    private let zoom: ZoomState
    private let photo = CALayer()
    private let focus = CAShapeLayer()
    private let focusEdge = CAShapeLayer()
    /// Dark under light, so that the outline is seen on any photo.
    private let outlines = [CAShapeLayer(), CAShapeLayer()]
    private var outlined: [PhotoFacts.Area] = []
    private var picture: Picture?
    private var full: Picture?
    /// As it is in the file.
    private var size = CGSize.zero
    private var room = ClearRoom()
    private var turn = LiveTurn.none
    private var areas: [PhotoFacts.Area] = []
    private let painted = CALayer()
    private let lines = CALayer()
    private var guides: PhotoGuides?
    private let spotted = CALayer()
    private var spots: MeterSpots?
    /// The measuring point that is being dragged.
    private var heldSpot: Int?
    private var pointed: PointedColor?
    private var tracking: NSTrackingArea?
    private var pointer: NSPoint?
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
        // Dark around it, or it is lost on white.
        let frames: [(CAShapeLayer, CGColor, CGFloat)] = [(focusEdge, CGColor(gray: 0, alpha: 0.45), 4), (focus, NSColor.systemGreen.cgColor, 2)]
        for (layer, color, width) in frames {
            (layer.fillColor, layer.strokeColor, layer.lineWidth) = (nil, color, width)
        }
        // No smoothing up close, where each of its pixels says something about the photo.
        painted.magnificationFilter = .nearest
        photo.addSublayer(painted)
        layer?.addSublayer(photo)
        layer?.addSublayer(lines)
        layer?.addSublayer(focusEdge)
        layer?.addSublayer(focus)
        for (line, look) in zip(outlines, [(NSColor.black.withAlphaComponent(0.55), 4.0), (NSColor.white, 2.0)]) {
            line.fillColor = nil
            (line.strokeColor, line.lineWidth) = (look.0.cgColor, look.1)
            layer?.addSublayer(line)
        }
        // Nothing of a drawing is seen where the photo is cut away.
        for layer in [ink, wet] { layer.masksToBounds = true }
        layer?.addSublayer(ink)
        layer?.addSublayer(wet)
        layer?.addSublayer(spotted)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    fileprivate func show(_ picture: Picture?, _ full: Picture?, _ size: CGSize?, _ areas: [PhotoFacts.Area], _ turn: LiveTurn) {
        let new = size ?? full?.size ?? picture?.size ?? .zero
        guard picture != self.picture || full != self.full || new != self.size || areas != self.areas || turn != self.turn else { return }
        let isTurned = turn != self.turn
        (self.picture, self.full, self.size, self.areas, self.turn) = (picture, full, new, areas, turn)
        arrange()
        if isTurned { quietly { dryInk(); wetInk() } }
        report()
    }

    fileprivate func keepClear(_ new: ClearRoom) {
        guard new != room else { return }
        room = new
        arrange()
    }

    fileprivate func lay(_ paint: Picture?, _ guides: PhotoGuides?) {
        let surface = paint?.surface
        if painted.contents as AnyObject? !== surface { quietly { painted.contents = surface } }
        if guides != self.guides {
            self.guides = guides
            quietly(drawLines)
        }
    }

    fileprivate func mark(_ new: MeterSpots?) {
        guard new != spots else { return }
        if new?.isPlacing != spots?.isPlacing { window?.invalidateCursorRects(for: self) }
        spots = new
        quietly(drawSpots)
    }

    fileprivate func pick(_ new: ((CGPoint) -> Void)?) {
        let isNew = (new == nil) != (onPick == nil)
        onPick = new
        if isNew { window?.invalidateCursorRects(for: self) }
    }

    private func drawSpots() { spotted.sublayers = spots?.layers(in: spotted.bounds.size, scale: window?.backingScaleFactor ?? 2) }

    private func drawLines() { lines.sublayers = guides?.layers(in: lines.bounds.size) }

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

    private func dryInk() { ink.sublayers = sketch.lines.flatMap { $0.moved(turn.shown).layers(in: ink.bounds.size) } }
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

    /// As it is turned on screen.
    private var shownSize: CGSize { turn.isSideways ? CGSize(width: size.height, height: size.width) : size }

    /// The whole photo, in points for each of its pixels.
    private var fitting: CGFloat {
        let size = shownSize
        return size.width > 0 && size.height > 0 ? room.place(size, in: bounds.size).width / size.width : 1
    }

    /// Where the photo is, in this view.
    private var place: CGRect {
        guard let level = zoom.level else { return size.width > 0 && size.height > 0 ? room.place(shownSize, in: bounds.size) : .zero }
        let scale = level / (window?.backingScaleFactor ?? 2)
        let (width, height) = (shownSize.width * scale, shownSize.height * scale)
        func start(_ length: CGFloat, _ room: CGFloat, _ center: CGFloat) -> CGFloat {
            // A photo smaller than the view sits in its middle. A larger one never shows a gap at its edge.
            length <= room ? (room - length) / 2 : min(max(room / 2 - center * length, room - length), 0)
        }
        return CGRect(x: start(width, bounds.width, zoom.center.x), y: start(height, bounds.height, zoom.center.y), width: width, height: height)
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
        let frame = CGRect(x: (place.minX * scale).rounded() / scale, y: (place.minY * scale).rounded() / scale, width: place.width, height: place.height)
        photo.bounds = CGRect(origin: .zero, size: turn.isSideways ? CGSize(width: frame.height, height: frame.width) : frame.size)
        photo.position = CGPoint(x: frame.midX, y: frame.midY)
        photo.setAffineTransform(turn.transform)
        photo.magnificationFilter = (zoom.level ?? 0) >= 2 ? .nearest : .linear
        painted.frame = photo.bounds
        let path = CGMutablePath()
        for area in areas {
            let area = turn.shown(CGRect(x: area.x, y: area.y, width: area.width, height: area.height))
            path.addRect(CGRect(x: place.minX + area.minX * place.width, y: place.minY + area.minY * place.height,
                                width: area.width * place.width, height: area.height * place.height))
        }
        let isResized = ink.bounds.size != frame.size
        ink.frame = frame
        wet.frame = frame
        lines.frame = frame
        spotted.frame = frame
        if isResized { dryInk(); wetInk(); drawLines(); drawSpots() }
        for layer in [focusEdge, focus] {
            layer.frame = bounds
            layer.path = path
            layer.contentsScale = scale
        }
        let rings = CGMutablePath()
        for area in outlined {
            let area = turn.shown(CGRect(x: area.x, y: area.y, width: area.width, height: area.height))
            // Around the place and never across it, and large enough to find on the whole photo.
            let ring = CGRect(x: place.minX + area.minX * place.width, y: place.minY + area.minY * place.height, width: area.width * place.width, height: area.height * place.height)
                .insetBy(dx: -8, dy: -8)
            let wide = ring.insetBy(dx: min((ring.width - 28) / 2, 0), dy: min((ring.height - 28) / 2, 0))
            rings.addRoundedRect(in: wide, cornerWidth: min(8, wide.width / 2), cornerHeight: min(8, wide.height / 2))
        }
        for line in outlines { (line.frame, line.path, line.contentsScale) = (bounds, rings, scale) }
    }

    // MARK: The color under the pointer

    fileprivate func watch(_ new: PointedColor?) {
        guard new !== pointed else { return }
        pointed?.show(nil, from: self)
        pointed = new
        if let tracking { removeTrackingArea(tracking) }
        tracking = nil
        pointer = nil
        guard new != nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
        // It can be on the photo already.
        pointer = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }
        report()
    }

    override func mouseMoved(with event: NSEvent) { point(at: event) }
    override func mouseEntered(with event: NSEvent) { point(at: event) }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        report()
    }

    private func point(at event: NSEvent) {
        guard pointed != nil else { return }
        pointer = convert(event.locationInWindow, from: nil)
        report()
    }

    private func report() {
        guard let pointed else { return }
        guard let pointer, bounds.contains(pointer), place.contains(pointer), let picture = full ?? picture else { return pointed.show(nil, from: self) }
        pointed.show(picture.color(at: turn.sent(spot(pointer))), from: self)
    }

    /// A place in this view, in parts of the photo as it is turned on screen.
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
        if let spots, onPick == nil, size.width > 0 {
            heldSpot = spots.isPlacing ? onPlace(spot(point)) : spots.point(near: point, in: place)
            if heldSpot != nil || spots.isPlacing { return }
        }
        pressed = point
        last = pressed
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if pen != nil || onPick != nil || spots?.isPlacing == true { addCursorRect(bounds, cursor: .crosshair) }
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
        if let heldSpot { return onMove(heldSpot, spot(point)) }
        guard let last else { return }
        if zoom.level != nil { move(by: CGSize(width: point.x - last.x, height: point.y - last.y)) }
        self.last = point
        self.point(at: event)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isStroking {
            isStroking = false
            if let stroke, stroke.isLarge(width: place.width, height: place.height), onDraw(stroke.moved(turn.sent)) { return }
            stroke = nil
            quietly(wetInk)
            return
        }
        if heldSpot != nil {
            heldSpot = nil
            return
        }
        guard let pressed else { return }
        self.pressed = nil
        let travel = CGSize(width: point.x - pressed.x, height: point.y - pressed.y)
        self.point(at: event)
        if hypot(travel.width, travel.height) < 4 {
            if let onPick { if place.contains(point) { onPick(spot(point)) } } else if let onClick { onClick() } else { zoom.toggle(at: spot(point)) }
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
        defer { report() }
        if let onWheel {
            // A notch of a wheel is a few points of a trackpad.
            let travel = event.type == .scrollWheel ? event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 8) : 0
            if event.type == .magnify { onWheel(1 + event.magnification) } else if travel != 0, event.momentumPhase.isEmpty { onWheel(exp(travel * 0.003)) }
            return true
        }
        switch event.type {
        case .magnify:
            let now = zoom.level ?? fitting * (window?.backingScaleFactor ?? 2)
            let next = now * (1 + event.magnification)
            let isWhole = next <= fitting * (window?.backingScaleFactor ?? 2)
            guard !isWhole else { zoom.zoom(to: nil); return true }
            // The spot under the fingers stays under them.
            let spot = spot(point)
            let scale = next / (window?.backingScaleFactor ?? 2)
            zoom.zoom(to: next, at: CGPoint(x: spot.x + (bounds.midX - point.x) / (shownSize.width * scale),
                                            y: spot.y + (bounds.midY - point.y) / (shownSize.height * scale)))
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

extension LiveTurn {
    /// Turns a layer around its middle. Written out, because the cosine of a right angle is not quite zero, which would soften the photo.
    var transform: CGAffineTransform {
        switch self {
        case .none: return .identity
        case .right: return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
        case .half: return CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
        case .left: return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
        }
    }

    /// For a small picture, which SwiftUI draws.
    var orientation: Image.Orientation {
        switch self {
        case .none: return .up
        case .right: return .right
        case .half: return .down
        case .left: return .left
        }
    }
}

extension Sketch.Line {
    /// The same line with every point somewhere else.
    func moved(_ move: (CGPoint) -> CGPoint) -> Sketch.Line {
        var line = self
        line.points = points.map { point in
            let new = move(CGPoint(x: point.x, y: point.y))
            return Sketch.Point(x: new.x, y: new.y)
        }
        return line
    }
}
