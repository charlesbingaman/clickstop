import AppKit

/// How the glass of a switch gets to where it shall be: like a spring that never swings over, as the system moves its own.
/// All of it is known from the start. So it goes on while the app is busy, and can be turned round wherever it is.
struct Glide: Equatable {
    let start: CFTimeInterval
    /// The middle of the glass, and how fast it is at the start, in points per second.
    var from: CGFloat, speed: CGFloat = 0
    let to: CGFloat
    /// How far it is off the ground at the start, from 0 to 1.
    var lift: CGFloat = 0
    /// How long after the start it begins to sink. Not at all while it is held.
    var sinks: CFTimeInterval? = Glide.stay
    /// How hard the spring pulls. In a hand it has to follow more closely.
    var pull: CGFloat = 25

    /// Long enough up to be seen after the quickest click.
    static let stay: CFTimeInterval = 0.14
    private static let rise: CFTimeInterval = 0.1, fall: CFTimeInterval = 0.2

    /// After this much time it is less than a tenth of a point from its place, and on the ground if nobody holds it.
    var length: CFTimeInterval { max(10 / pull, (sinks ?? 0) + Self.fall, Self.rise) }

    func place(at time: CFTimeInterval) -> CGFloat {
        let t = CGFloat(max(time - start, 0)), off = from - to
        return to + (off + (speed + pull * off) * t) * exp(-pull * t)
    }

    func speed(at time: CFTimeInterval) -> CGFloat {
        let t = CGFloat(max(time - start, 0)), push = speed + pull * (from - to)
        return (speed - pull * push * t) * exp(-pull * t)
    }

    func lift(at time: CFTimeInterval) -> CGFloat {
        let t = max(time - start, 0)
        // Each step of a hand turns it, so it has to go on rising as if it had not been turned.
        let up = Self.ease(Self.part(of: lift) + t / Self.rise)
        guard let sinks else { return up }
        return up * (1 - Self.ease((t - sinks) / Self.fall))
    }

    /// Goes somewhere else from now on, with the speed and the lift it has.
    func turned(to other: CGFloat, at time: CFTimeInterval, sinks: CFTimeInterval?, pull: CGFloat = 25) -> Glide {
        Glide(start: time, from: place(at: time), speed: speed(at: time), to: other, lift: lift(at: time), sinks: sinks, pull: pull)
    }

    static func ease(_ part: Double) -> CGFloat {
        let x = CGFloat(min(max(part, 0), 1))
        return x * x * (3 - 2 * x)
    }

    /// How much of the time has passed when `ease` gives this.
    static func part(of ease: CGFloat) -> Double {
        let height = Double(min(max(ease, 0), 1))
        return 0.5 - sin(asin(1 - 2 * height) / 3)
    }
}

/// The glass of a switch while it moves: a lens that lifts off, slides over the words and settles. The system does not always
/// have one: at each start of an app it picks a control whose glass slides or one whose glass jumps. And where it slides,
/// the main thread moves it step by step, so it stands still while a new view is built. This one is handed to the window
/// server as a whole beforehand. At rest there is only the system's control, with all it does by itself in each look.
@available(macOS 26, *)
final class SwitchGlass {
    /// Lie under the control, from the lowest.
    let layers: [NSView]
    /// Where the glass rests, for each word.
    let rests: [CGRect]
    /// The word that it goes to or is at.
    private(set) var index: Int
    private let control: NSSegmentedControl
    /// The system's glass at rest without a word, and the words without the glass.
    private let pill: NSSegmentedControl, words: NSView
    private let lens: NSView
    private let shine = NSView(), rim = CAGradientLayer()
    /// The words as seen through the lens. They are missing from the others there.
    private let near: NSView, nearWords: NSSegmentedControl
    private let lensShape = CALayer(), hole = CAShapeLayer()
    private var glide: Glide?
    /// When it left the ground.
    private var began: CFTimeInterval = 0
    private var end: DispatchWorkItem?

    /// How much larger the lens gets than the glass at rest, and the words in it.
    private let growth: CGSize
    private static let zoom: CGFloat = 0.07
    /// At the end the system's control takes over within one frame. If one faded into the other, the words would lie on
    /// each other and look bold for a moment. This much later everything is cleared away, when that frame has surely been seen.
    private static let takeover: CFTimeInterval = 0.05

    /// `blank` makes a control as large as this one with nothing chosen, and with or without its words.
    init(for control: NSSegmentedControl, rests: [CGRect], lift: CGFloat, blank: (_ hasWords: Bool) -> NSSegmentedControl) {
        (self.control, self.rests, index) = (control, rests, control.selectedSegment)
        growth = CGSize(width: lift + 5, height: lift)
        pill = blank(false)
        nearWords = blank(true)
        words = NSView(frame: control.frame)
        near = NSView(frame: control.frame)
        let room = rests.first ?? .zero, widest = rests.map(\.width).max() ?? 0
        let size = CGSize(width: widest + growth.width, height: room.height + growth.height)
        lens = NSView(frame: CGRect(x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height))
        layers = [words, lens, pill, near]
        let farWords = blank(true)
        words.addSubview(farWords)
        near.addSubview(nearWords)
        for each in layers {
            each.wantsLayer = true
            each.clipsToBounds = false
            each.alphaValue = 0
            each.setAccessibilityHidden(true)
        }
        for each in [farWords, nearWords] { each.wantsLayer = true }
        addGlass()
        cutWords()
        for each in [farWords, nearWords] { each.layer?.mask = Self.only(rests) }
    }

    /// Without the lines that the system draws between two words when neither is chosen.
    private static func only(_ places: [CGRect]) -> CALayer {
        let shape = CAShapeLayer(), path = CGMutablePath()
        path.addRects(places.map { $0.insetBy(dx: -1, dy: -4) })
        (shape.path, shape.fillColor) = (path, .black)
        return shape
    }

    private func addGlass() {
        let glass = NSGlassEffectView(frame: lens.bounds)
        glass.cornerRadius = lens.bounds.height / 2
        // The toolbar draws all glass in it as one, at the places that the main thread tells. In a container of its own it stays with its view.
        let container = NSGlassEffectContainerView(frame: lens.bounds), inside = NSView(frame: lens.bounds)
        inside.addSubview(glass)
        container.contentView = inside
        lens.addSubview(container)
        addShine()
    }

    /// How bright glass is on its own depends on the version of macOS: on black, that of macOS 26 is as dark as the switch and
    /// has hardly a rim. So the glass at rest lies on the lens all the way, and the lens has a little light and a rim itself.
    private func addShine() {
        shine.frame = lens.bounds
        shine.wantsLayer = true
        shine.layer?.cornerRadius = lens.bounds.height / 2
        let line = CALayer()
        for each in [rim, line] { each.frame = lens.bounds }
        (line.cornerRadius, line.borderWidth, line.borderColor) = (lens.bounds.height / 2, 1, .black)
        rim.mask = line
        shine.layer?.addSublayer(rim)
        lens.addSubview(shine)
    }

    private var isDark: Bool { control.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    /// Light on dark ground, and a line of shade on light ground. The rim is strongest above and below, as light falls on glass.
    private func colorShine() {
        let isDark = isDark
        shine.layer?.backgroundColor = CGColor(gray: 1, alpha: isDark ? 0.04 : 0)
        rim.colors = [1, 0.35, 0.7].map { CGColor(gray: isDark ? 1 : 0, alpha: $0 * (isDark ? 0.4 : 0.12)) }
    }

    /// Real glass folds letters this small into blots. So they are cut at its rim, and a little larger inside, as the system has them.
    private func cutWords() {
        let size = lens.frame.size, middle = CGPoint(x: lens.frame.midX, y: lens.frame.midY)
        lensShape.bounds = CGRect(origin: .zero, size: size)
        lensShape.cornerRadius = size.height / 2
        lensShape.backgroundColor = .black
        let path = CGMutablePath()
        path.addRect(CGRect(x: -2000, y: -200, width: 4000, height: 400))
        path.addRoundedRect(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height),
                            cornerWidth: size.height / 2, cornerHeight: size.height / 2)
        (hole.path, hole.fillRule, hole.fillColor) = (path, .evenOdd, .black)
        for shape in [lensShape, hole] { (shape.position, shape.contentsScale) = (middle, 2) }
        near.layer?.mask = lensShape
        words.layer?.mask = hole
    }

    /// Goes to a word. While it is held it stays off the ground. It sets off `atOnce` if the app will be busy right after,
    /// but not from within an update of a view.
    func slide(to index: Int, isHeld: Bool = false, atOnce: Bool = true) {
        guard rests.indices.contains(index) else { return rest(at: index) }
        let now = CACurrentMediaTime()
        if glide == nil { began = now }
        let isLetGo = glide.map { $0.sinks == nil } ?? false
        move(to: rests[index].midX, sinks: isHeld ? nil : isLetGo ? max(began + Glide.stay - now, 0.02) : Glide.stay, pull: 25, at: now)
        self.index = index
        show(atOnce: atOnce)
    }

    /// Follows a hand.
    func follow(_ x: CGFloat) {
        guard let first = rests.first, let last = rests.last else { return }
        move(to: min(max(x, first.midX), last.midX), sinks: nil, pull: 70, at: CACurrentMediaTime())
        show(atOnce: true)
    }

    /// Is there at once, without a way.
    func rest(at index: Int) {
        self.index = index
        end?.cancel()
        guard glide != nil else { return }
        (glide, end) = (nil, nil)
        still {
            control.alphaValue = 1
            for each in layers { each.alphaValue = 0 }
            for each in moving {
                for path in ["opacity", "transform"] { each.removeAnimation(forKey: "glass " + path) }
            }
        }
    }

    /// Another toolbar has it now. There it is where it would have been.
    func goOn() { if glide != nil { still(animate) } }

    private var moving: [CALayer] { [control.layer, pill.layer, words.layer, lens.layer, near.layer, nearWords.layer, lensShape, hole].compactMap { $0 } }

    private func move(to x: CGFloat, sinks: CFTimeInterval?, pull: CGFloat, at now: CFTimeInterval) {
        let resting = Glide(start: now, from: rests.indices.contains(index) ? rests[index].midX : x, to: x, sinks: sinks, pull: pull)
        glide = glide?.turned(to: x, at: now, sinks: sinks, pull: pull) ?? resting
    }

    private func show(atOnce: Bool) {
        if pill.selectedSegment != index {
            pill.selectedSegment = index
            // Between more than two words there are lines, which stay where they are.
            if rests.count > 2 { pill.layer?.mask = Self.only([rests[index]]) }
            pill.layoutSubtreeIfNeeded()
            pill.displayIfNeeded()
        }
        still {
            colorShine()
            control.alphaValue = 0
            for each in layers { each.alphaValue = 1 }
            animate()
        }
        if atOnce { CATransaction.flush() }
        end?.cancel()
        guard let glide, glide.sinks != nil else { return end = nil }
        let end = DispatchWorkItem { [weak self] in
            guard let self else { return }
            rest(at: self.index)
        }
        self.end = end
        DispatchQueue.main.asyncAfter(deadline: .now() + glide.length + Self.takeover, execute: end)
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private func animate() {
        guard let glide, rests.indices.contains(index) else { return }
        // The system's glass slides then too, but hardly lifts.
        let isCalm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let times = (0...Int(((glide.length + Self.takeover) * 120).rounded(.up))).map { glide.start + Double($0) / 120 }
        let steps = times.map { (x: glide.place(at: $0), lift: glide.lift(at: $0) * (isCalm ? 0.4 : 1)) }
        let boxes = steps.map { step in
            let width = Self.width(at: step.x, over: rests) + growth.width * step.lift
            let height = rests[index].height + growth.height * step.lift
            return CGRect(x: step.x - width / 2, y: rests[index].midY - height / 2, width: width, height: height)
        }
        // In the dark the lens is never less bright than the glass at rest, which lies on it. Light glass is clear, as the
        // system's is: there the glass at rest gets paler, and the rim shows where it is.
        let isDark = isDark
        run("opacity", steps.map { min(2.5 * $0.lift, 1) * (isDark ? 0.6 : 1) }, on: lens.layer, for: glide)
        let isHeld = glide.sinks == nil, settled = glide.start + glide.length
        let comes: [CGFloat] = times.map { isHeld || $0 < settled ? 0 : 1 }
        run("opacity", comes, on: control.layer, for: glide, isStepped: true)
        for each in [words, near] { run("opacity", comes.map { 1 - $0 }, on: each.layer, for: glide, isStepped: true) }
        run("opacity", zip(steps, comes).map { (1 - (isDark ? 0 : 0.5) * min(1.5 * $0.lift, 1)) * (1 - $1) }, on: pill.layer, for: glide, isStepped: true)
        for (layer, from) in [(pill.layer, rests[index]), (lens.layer, lens.frame), (lensShape, lens.frame), (hole, lens.frame)] {
            guard let layer else { continue }
            run("transform", boxes.map { Self.shape(from, as: $0, around: layer.position) }, on: layer, for: glide)
        }
        guard let layer = nearWords.layer else { return }
        run("transform", zip(steps, boxes).map { step, box in
            let zoom = 1 + Self.zoom * step.lift
            let off = CGPoint(x: (box.midX - layer.position.x) * (1 - zoom), y: (box.midY - layer.position.y) * (1 - zoom))
            return CATransform3DScale(CATransform3DMakeTranslation(off.x, off.y, 0), zoom, zoom, 1)
        }, on: layer, for: glide)
    }

    private func run(_ path: String, _ values: [Any], on layer: CALayer?, for glide: Glide, isStepped: Bool = false) {
        guard let layer else { return }
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.values = values
        if isStepped { animation.calculationMode = .discrete }
        animation.duration = Double(values.count - 1) / 120
        animation.beginTime = layer.convertTime(glide.start, from: nil)
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        layer.add(animation, forKey: "glass " + path)
    }

    /// What brings one box to where another is, for a layer that turns around this point.
    static func shape(_ from: CGRect, as to: CGRect, around pin: CGPoint) -> CATransform3D {
        let wide = to.width / from.width, high = to.height / from.height
        let move = CGPoint(x: to.midX - pin.x - wide * (from.midX - pin.x), y: to.midY - pin.y - high * (from.midY - pin.y))
        return CATransform3DScale(CATransform3DMakeTranslation(move.x, move.y, 0), wide, high, 1)
    }

    /// As wide as the word below it, and between two words in between.
    static func width(at x: CGFloat, over rests: [CGRect]) -> CGFloat {
        guard let first = rests.first, let last = rests.last else { return 0 }
        guard x > first.midX else { return first.width }
        for (left, right) in zip(rests, rests.dropFirst()) where x < right.midX {
            return left.width + (right.width - left.width) * (x - left.midX) / (right.midX - left.midX)
        }
        return last.width
    }
}
