import AppKit
import LiveTools
import SwiftUI
import Words

/// The chart of the view that is chosen, on the same dark ground in every appearance, because light is drawn on it.
/// A swipe or scrolling goes to the next view.
struct ScopeChart: View {
    @ObservedObject var feed: ScopeFeed
    @ObservedObject var settings: ScreenSettings
    let warnings: ScopeWarnings
    var isMirrored = false
    var isWhole = true
    /// A click that nothing in the chart needs.
    var onTap: (() -> Void)?

    private enum Limit { case shadows, highlights }
    @ViewState private var held: Limit?
    @ViewState private var hasSwiped = false
    @ViewState private var pointer: CGPoint?
    @ViewState private var hasCursor = false

    private var scopes: ScopeChoices { settings.choices.scopes }

    var body: some View {
        let limits = warnings.limits.wrappedValue, kind = scopes.kind
        GeometryReader { space in
            let size = space.size, plot = ScopeDrawing.plot(kind, size)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.control).fill(Color(hex: 0x0B0D10))
                Canvas { context, size in
                    ScopeDrawing(reading: feed.reading, scopes: scopes, limits: limits, showsHighlights: warnings.highlights.wrappedValue,
                                 showsShadows: warnings.shadows.wrappedValue, isMirrored: isMirrored, isWhole: isWhole).draw(context, size)
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.control))
                if kind == .histogram {
                    if warnings.shadows.wrappedValue { line(TonePaint.shadowColor, loc("Limit for shadows"), limits.shadows, plot) { change(.shadows, to: $0) } }
                    if warnings.highlights.wrappedValue { line(TonePaint.highlightColor, loc("Limit for highlights"), limits.highlights, plot) { change(.highlights, to: $0) } }
                }
                if let pointer, held == nil, let words = words(at: pointer, plot) {
                    Text(words).font(Theme.text(11, .medium)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.black.opacity(0.7), in: Capsule())
                        .padding(5)
                        // Never below the pointer.
                        .frame(maxWidth: .infinity, alignment: pointer.x > size.width / 2 ? .leading : .trailing)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(drag(size, plot))
            .onContinuousHover { phase in
                if case .active(let place) = phase {
                    pointer = place
                    point(nearest(to: place.x, plot) != nil)
                } else {
                    pointer = nil
                    point(false)
                }
            }
            .onDisappear { point(false) }
        }
        .background(ScrollSteps { settings.turnScope($0) })
        .accessibilityElement(children: .contain)
        .accessibilityLabel(loc(key: kind.rawValue))
        .accessibilityValue(feed.reading.map { loc("Middle \(Light.text($0.tones.middle)) stops, contrast \(Int($0.tones.contrast.rounded())) stops") } ?? "")
        .accessibilityAdjustableAction { settings.turnScope($0 == .increment ? 1 : -1) }
        .help(kind == .histogram && (warnings.shadows.wrappedValue || warnings.highlights.wrappedValue) ? loc("Drag a line to change where the warning starts") : kind.hint)
    }

    // MARK: Fingers and the pointer

    private func drag(_ size: CGSize, _ plot: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { drag in
            if held == nil, drag.translation == .zero { held = nearest(to: drag.startLocation.x, plot) }
            if let held { return change(held, to: Double((drag.location.x - plot.minX) / plot.width) * 100) }
            // Once for each swipe, however long it is.
            guard !hasSwiped, abs(drag.translation.width) > 36, abs(drag.translation.width) > abs(drag.translation.height) else { return }
            hasSwiped = true
            settings.turnScope(drag.translation.width < 0 ? 1 : -1)
        }.onEnded { drag in
            defer { (held, hasSwiped) = (nil, false) }
            guard held == nil, !hasSwiped, hypot(drag.translation.width, drag.translation.height) < 5 else { return }
            if scopes.kind == .zones, let zone = ScopeDrawing.zone(at: drag.location.x, plot) {
                settings.choices.scopes.zone = scopes.zone == zone ? nil : zone
            } else {
                onTap?()
            }
        }
    }

    private func line(_ color: Int, _ name: String, _ percent: Double, _ plot: CGRect, _ change: @escaping (Double) -> Void) -> some View {
        Rectangle().fill(Color(hex: color)).frame(width: 2)
            .overlay(alignment: .top) { RoundedRectangle(cornerRadius: Theme.notch).fill(Color(hex: color)).frame(width: 10, height: 14) }
            .offset(x: min(max(plot.minX + plot.width * percent / 100 - 1, 4), plot.maxX - 6))
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(loc("\(Int(percent.rounded())) percent"))
            .accessibilityAdjustableAction { change(percent + ($0 == .increment ? 1 : -1)) }
    }

    /// The line within reach of a finger, if its warning is on.
    private func nearest(to x: CGFloat, _ plot: CGRect) -> Limit? {
        guard scopes.kind == .histogram else { return nil }
        let limits = warnings.limits.wrappedValue
        var found: [(Limit, CGFloat)] = []
        if warnings.shadows.wrappedValue { found.append((.shadows, abs(x - plot.minX - plot.width * limits.shadows / 100))) }
        if warnings.highlights.wrappedValue { found.append((.highlights, abs(x - plot.minX - plot.width * limits.highlights / 100))) }
        return found.filter { $0.1 < 18 }.min { $0.1 < $1.1 }?.0
    }

    private func change(_ limit: Limit, to percent: Double) {
        func limited(_ range: ClosedRange<Double>) -> Double { min(max(percent.rounded(), range.lowerBound), range.upperBound) }
        switch limit {
        case .shadows: warnings.limits.wrappedValue.shadows = limited(ToneLimits.shadowRange)
        case .highlights: warnings.limits.wrappedValue.highlights = limited(ToneLimits.highlightRange)
        }
    }

    private func point(_ isNear: Bool) {
        guard isNear != hasCursor else { return }
        hasCursor = isNear
        if isNear { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
    }

    /// What the place under the pointer stands for.
    private func words(at place: CGPoint, _ plot: CGRect) -> String? {
        guard let reading = feed.reading, plot.contains(place) else { return nil }
        func light(_ part: CGFloat) -> String { loc("\(Int((part * 100).rounded()))%, \(Light.text(Light.stops(Double(part) * 255))) stops") }
        switch scopes.kind {
        case .histogram:
            let part = (place.x - plot.minX) / plot.width, level = min(max(Int((part * 255).rounded()), 0), 255)
            let list = reading.tones.brightness, all = max(list.reduce(0, +), 1)
            return loc("\(light(part)), \(PhotoTones.text(Double(list[level...].reduce(0, +)) / Double(all))) is brighter")
        case .waveform, .parade:
            return light((plot.maxY - place.y) / plot.height)
        case .vectorscope:
            let radius = plot.width / 2, spot = CGPoint(x: (place.x - plot.midX) / radius, y: (plot.midY - place.y) / radius)
            guard hypot(spot.x, spot.y) <= 1 else { return nil }
            let color = VectorMarks.color(at: spot, zoom: scopes.zoom)
            return loc("Hue \(color.degrees)°, saturation \(Int((color.strength * 100).rounded()))%")
        case .zones:
            guard let zone = ScopeDrawing.zone(at: place.x, plot) else { return nil }
            return loc("Zone \(zone): \(PhotoTones.text(reading.tones.zoneShares[zone]))")
        }
    }
}

/// Draws one measurement.
struct ScopeDrawing {
    let reading: ScopeReading?
    let scopes: ScopeChoices
    let limits: ToneLimits
    let showsHighlights: Bool
    let showsShadows: Bool
    let isMirrored: Bool
    let isWhole: Bool

    private static let red = Color(hex: 0xFF453A), green = Color(hex: 0x30D158), blue = Color(hex: 0x4084FF)
    private static let skin = Color(hex: 0xF0B48C)
    private static let faint = Color.white.opacity(0.13), words = Color.white.opacity(0.62)

    /// Where the measurement is, without its scale.
    static func plot(_ kind: ScopeKind, _ size: CGSize) -> CGRect {
        let hasScale = size.height >= 90
        switch kind {
        case .histogram: return CGRect(x: 0, y: 4, width: max(size.width, 1), height: max(size.height - (hasScale ? 19 : 4), 1))
        case .waveform, .parade: return CGRect(x: hasScale ? 24 : 4, y: 6, width: max(size.width - (hasScale ? 30 : 8), 1), height: max(size.height - 12, 1))
        case .vectorscope:
            let side = max(min(size.width, size.height) - 8, 1)
            return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
        case .zones: return CGRect(x: 6, y: 6, width: max(size.width - 12, 1), height: max(size.height - 12, 1))
        }
    }

    static func zone(at x: CGFloat, _ plot: CGRect) -> Int? {
        let zone = Int(((x - plot.minX) / plot.width * CGFloat(PhotoTones.zones)).rounded(.down))
        return (0..<PhotoTones.zones).contains(zone) ? zone : nil
    }

    func draw(_ context: GraphicsContext, _ size: CGSize) {
        let plot = Self.plot(scopes.kind, size)
        switch scopes.kind {
        case .histogram: histogram(context, plot, hasScale: plot.maxY + 12 < size.height)
        case .waveform, .parade: wave(context, plot)
        case .vectorscope: vectorscope(context, plot)
        case .zones: zones(context, plot)
        }
    }

    /// The measurement of the view that was on show before must not appear in this one.
    private var picture: Image? {
        guard let reading, reading.wish.kind == scopes.kind, reading.wish.zoom == scopes.zoom || scopes.kind != .vectorscope else { return nil }
        return reading.image?.picture.map { Image(decorative: $0, scale: 1) }
    }

    private func write(_ text: String, _ color: Color = words, _ size: CGFloat = 9, _ weight: Font.Weight = .medium, at place: CGPoint, _ anchor: UnitPoint = .center,
                       _ context: GraphicsContext) {
        context.draw(Text(text).font(.system(size: size, weight: weight)).foregroundStyle(color), at: place, anchor: anchor)
    }

    /// The points with their colors, for as long as they fit the measurement.
    private var points: [(point: MeterPoint, patch: Patch)] {
        guard let reading, isWhole, reading.patches.count == scopes.points.count else { return [] }
        return Array(zip(scopes.points, reading.patches)).map { ($0.0, $0.1) }
    }

    /// The rings of the points, and their letters where each can be read. The letters keep off what else is written there.
    private func mark(_ spots: [(point: MeterPoint, place: CGPoint)], in room: CGRect, avoiding others: [CGRect] = [], _ context: GraphicsContext) {
        let letters = PointLetters.places(of: spots.map(\.place), in: room, avoiding: others)
        for (spot, letter) in zip(spots, letters) where PointLetters.isFar(letter, from: spot.place) {
            var line = Path()
            line.move(to: spot.place)
            line.addLine(to: letter)
            context.stroke(line, with: .color(.white.opacity(0.7)), lineWidth: 1)
        }
        for spot in spots {
            let ring = Path(ellipseIn: CGRect(x: spot.place.x - 4, y: spot.place.y - 4, width: 8, height: 8))
            context.stroke(ring, with: .color(.black.opacity(0.7)), lineWidth: 3.5)
            context.stroke(ring, with: .color(.white), lineWidth: 1.5)
        }
        // With a dark edge all round, because in the histogram of a bright picture they stand on a light gray.
        for (spot, letter) in zip(spots, letters) {
            let text = Text(spot.point.letter).font(.system(size: 10, weight: .bold))
            let edge = context.resolve(text.foregroundStyle(.black.opacity(0.6))), face = context.resolve(text.foregroundStyle(.white))
            for (x, y) in [(-1, 0), (1, 0), (0, -1), (0, 1), (-0.7, -0.7), (0.7, -0.7), (-0.7, 0.7), (0.7, 0.7)] {
                context.draw(edge, at: CGPoint(x: letter.x + x, y: letter.y + y))
            }
            context.draw(face, at: letter)
        }
    }

    // MARK: Histogram

    private func histogram(_ context: GraphicsContext, _ plot: CGRect, hasScale: Bool) {
        for stops in -5...2 {
            let x = (plot.minX + plot.width * Light.level(at: Double(stops)) / 255).rounded()
            context.fill(Path(CGRect(x: x, y: plot.minY, width: 1, height: plot.height)), with: .color(stops == 0 ? .white.opacity(0.3) : Self.faint))
            if hasScale, stops.isMultiple(of: 2) {
                write(Light.text(Double(stops)).replacingOccurrences(of: ".0", with: ""), at: CGPoint(x: x, y: plot.maxY + 8), .center, context)
            }
        }
        guard let tones = reading?.tones else { return }
        let heights = tones.heights(liftsSmall: scopes.liftsSmall)
        func outline(_ list: [Double], _ room: CGRect) -> Path {
            var path = Path()
            for (index, height) in list.enumerated() {
                let point = CGPoint(x: room.minX + room.width * CGFloat(index) / CGFloat(list.count - 1), y: room.maxY - room.height * height)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return path
        }
        func area(_ list: [Double], _ room: CGRect) -> Path {
            var path = outline(list, room)
            path.addLine(to: CGPoint(x: room.maxX, y: room.maxY))
            path.addLine(to: CGPoint(x: room.minX, y: room.maxY))
            path.closeSubpath()
            return path
        }
        switch scopes.channels {
        case .together:
            // Light adds up: where all three colors are, it is a light gray.
            context.drawLayer { layer in
                layer.blendMode = .plusLighter
                layer.fill(area(heights.red, plot), with: .color(Color(hex: 0x8A2620)))
                layer.fill(area(heights.green, plot), with: .color(Color(hex: 0x1D6A35)))
                layer.fill(area(heights.blue, plot), with: .color(Color(hex: 0x1F3C8C)))
            }
            // Brightness as a line. Its dark edge keeps it apart from the gray.
            let brightness = outline(heights.brightness, plot)
            context.stroke(brightness, with: .color(.black.opacity(0.6)), lineWidth: 3.5)
            context.stroke(brightness, with: .color(.white), lineWidth: 1.5)
        case .brightness:
            context.fill(area(heights.brightness, plot), with: .color(.white.opacity(0.75)))
        case .apart:
            let height = plot.height / 3
            for (index, (list, color)) in [(heights.red, Self.red), (heights.green, Self.green), (heights.blue, Self.blue)].enumerated() {
                let room = CGRect(x: plot.minX, y: plot.minY + CGFloat(index) * height + 3, width: plot.width, height: height - 4)
                context.fill(area(list, room), with: .color(color.opacity(0.85)))
                context.fill(Path(CGRect(x: plot.minX, y: room.maxY, width: plot.width, height: 1)), with: .color(Self.faint))
            }
        }
        // Points of about the same brightness stand above each other.
        var spots: [(point: MeterPoint, place: CGPoint)] = []
        for (point, patch) in points {
            var place = CGPoint(x: min(max(plot.minX + plot.width * patch.level / 255, 6), plot.maxX - 18), y: plot.maxY - 6)
            while spots.contains(where: { abs($0.place.x - place.x) < 20 && abs($0.place.y - place.y) < 14 }) { place.y -= 15 }
            spots.append((point, place))
        }
        mark(spots, in: plot, context)
    }

    // MARK: Waveform and parade

    private func wave(_ context: GraphicsContext, _ plot: CGRect) {
        func height(_ level: Double) -> CGFloat { (plot.maxY - plot.height * level / 255).rounded() }
        for stops in -4...2 {
            let y = height(Light.level(at: Double(stops)))
            context.fill(Path(CGRect(x: plot.minX, y: y, width: plot.width, height: 1)), with: .color(stops == 0 ? .white.opacity(0.3) : Self.faint))
            if plot.minX > 10, stops.isMultiple(of: 2) { write(Light.text(Double(stops)).replacingOccurrences(of: ".0", with: ""), at: CGPoint(x: plot.minX - 4, y: y), .trailing, context) }
        }
        for level in [0.0, 255] { context.fill(Path(CGRect(x: plot.minX, y: height(level), width: plot.width, height: 1)), with: .color(Self.faint)) }
        let isParade = scopes.kind == .parade
        let whole = CGFloat(3 * ScopeReading.paradeColumns + 2 * ScopeReading.paradeGap), step = CGFloat(ScopeReading.paradeColumns + ScopeReading.paradeGap)
        let parts = isParade ? (0..<3).map {
            CGRect(x: plot.minX + plot.width * CGFloat($0) * step / whole, y: plot.minY, width: plot.width * CGFloat(ScopeReading.paradeColumns) / whole, height: plot.height)
        } : [plot]
        if let picture {
            if isMirrored {
                for part in parts {
                    var flipped = context
                    flipped.clip(to: Path(part))
                    flipped.translateBy(x: 2 * part.midX, y: 0)
                    flipped.scaleBy(x: -1, y: 1)
                    flipped.draw(picture, in: plot)
                }
            } else {
                context.draw(picture, in: plot)
            }
        }
        // Lines across at the limits of the warnings.
        for (shows, percent, color) in [(showsHighlights, limits.highlights, TonePaint.highlightColor), (showsShadows, limits.shadows, TonePaint.shadowColor)] where shows {
            context.fill(Path(CGRect(x: plot.minX, y: height(percent * 2.55), width: plot.width, height: 1.5)), with: .color(Color(hex: color)))
        }
        if isParade {
            for (part, (name, color)) in zip(parts, [("R", Self.red), ("G", Self.green), ("B", Self.blue)]) {
                write(name, color, 10, .bold, at: CGPoint(x: part.minX + 3, y: plot.minY + 7), .leading, context)
            }
        }
        // Where a point is in the part that is measured.
        let area = reading?.wish.area ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let inside = points.filter { area.contains($0.point.place) }
        for (index, part) in parts.enumerated() {
            mark(inside.map { point, patch in
                let across = (point.x - area.minX) / area.width, level = isParade ? [patch.red, patch.green, patch.blue][index] : patch.level
                return (point, CGPoint(x: part.minX + part.width * (isMirrored ? 1 - across : across), y: height(level)))
            }, in: part, avoiding: isParade ? [CGRect(x: part.minX + 2, y: plot.minY + 1, width: 9, height: 12)] : [], context)
        }
    }

    // MARK: Vectorscope

    private func vectorscope(_ context: GraphicsContext, _ plot: CGRect) {
        let middle = CGPoint(x: plot.midX, y: plot.midY), radius = plot.width / 2
        func place(_ spot: CGPoint) -> CGPoint { CGPoint(x: middle.x + spot.x * radius, y: middle.y - spot.y * radius) }
        func edge(_ degrees: Double, _ part: Double = 1) -> CGPoint { place(CGPoint(x: cos(degrees * .pi / 180) * part, y: sin(degrees * .pi / 180) * part)) }
        for part in [0.25, 0.5, 0.75, 1] {
            let ring = Path(ellipseIn: CGRect(x: middle.x - radius * part, y: middle.y - radius * part, width: 2 * radius * part, height: 2 * radius * part))
            context.stroke(ring, with: .color(part == 1 ? .white.opacity(0.3) : Self.faint), lineWidth: 1)
        }
        context.fill(Path(CGRect(x: plot.minX, y: middle.y - 0.5, width: plot.width, height: 1)), with: .color(Self.faint))
        context.fill(Path(CGRect(x: middle.x - 0.5, y: plot.minY, width: 1, height: plot.height)), with: .color(Self.faint))
        if scopes.showsSkinLine {
            let (from, to) = (VectorMarks.skinAngle - VectorMarks.skinWidth, VectorMarks.skinAngle + VectorMarks.skinWidth)
            var band = Path()
            band.move(to: middle)
            for degrees in stride(from: from, through: to, by: 2) { band.addLine(to: edge(degrees)) }
            band.closeSubpath()
            context.fill(band, with: .color(Self.skin.opacity(0.16)))
        }
        if let picture { context.draw(picture, in: plot) }
        if scopes.showsSkinLine {
            var line = Path()
            line.move(to: middle)
            line.addLine(to: edge(VectorMarks.skinAngle))
            context.stroke(line, with: .color(Self.skin), lineWidth: 1)
        }
        var names: [CGRect] = []
        for target in VectorMarks.targets(zoom: scopes.zoom) {
            let color = Color(.sRGB, red: 0.35 + 0.65 * target.color.red, green: 0.35 + 0.65 * target.color.green, blue: 0.35 + 0.65 * target.color.blue)
            let far = hypot(target.place.x, target.place.y), direction = atan2(target.place.y, target.place.x) * 180 / .pi
            if far < 0.86 {
                let spot = place(target.place)
                context.stroke(Path(CGRect(x: spot.x - 4, y: spot.y - 4, width: 8, height: 8)), with: .color(color), lineWidth: 1)
            }
            let name = edge(direction, 1 - 9 / Double(max(radius, 10)))
            write(target.name, color, 10, .bold, at: name, .center, context)
            names.append(CGRect(x: name.x - 5, y: name.y - 6, width: 10, height: 12))
        }
        mark(points.map { point, patch in
            let spot = VectorMarks.place(patch, zoom: scopes.zoom), far = max(hypot(spot.x, spot.y), 1)
            return (point, place(CGPoint(x: spot.x / far, y: spot.y / far)))
        }, in: plot, avoiding: names, context)
    }

    // MARK: Zones

    private func zones(_ context: GraphicsContext, _ plot: CGRect) {
        let width = plot.width / CGFloat(PhotoTones.zones), shares = reading?.tones.zoneShares, most = max(shares?.max() ?? 1, 0.001)
        let hasNumbers = plot.height >= 80, foot: CGFloat = hasNumbers ? 28 : 12
        // The letters of the points have a row of their own above the bars.
        let points = points, head: CGFloat = points.isEmpty ? 0 : 14, room = plot.height - foot - head - (hasNumbers ? 13 : 0)
        for zone in 0..<PhotoTones.zones {
            let bar = CGRect(x: plot.minX + CGFloat(zone) * width + 1, y: 0, width: width - 2, height: 0), isMarked = scopes.zone == zone
            // The zone's own gray, as it is in the picture.
            let gray = Path(roundedRect: CGRect(x: bar.minX, y: plot.maxY - foot + 3, width: bar.width, height: 10), cornerRadius: 2)
            context.fill(gray, with: .color(Color(white: Double(zone) / 10)))
            context.stroke(gray, with: .color(.white.opacity(0.25)), lineWidth: 1)
            if hasNumbers { write("\(zone)", isMarked ? Color(hex: TonePaint.zoneColor) : zone == 5 ? .white : Self.words, 10, at: CGPoint(x: bar.midX, y: plot.maxY - 6), .center, context) }
            let letters = points.filter { PhotoTones.levels(of: zone).contains(Int($0.patch.level)) }.map(\.point.letter).joined()
            if !letters.isEmpty { write(letters, .white, letters.count > 2 ? 7.5 : 11, .bold, at: CGPoint(x: bar.midX, y: plot.minY + 5), .center, context) }
            guard let share = shares?[zone] else { continue }
            // What is there at all has a bar.
            let height = share > 0 ? max(room * share / most, 1.5) : 0, top = plot.maxY - foot - height
            context.fill(Path(roundedRect: CGRect(x: bar.minX, y: top, width: bar.width, height: height), cornerRadius: min(3, height / 2)),
                         with: .color(isMarked ? Color(hex: TonePaint.zoneColor) : .white.opacity(0.78)))
            if hasNumbers, share >= 0.005 { write("\(Int((share * 100).rounded()))", at: CGPoint(x: bar.midX, y: top - 6), .center, context) }
        }
    }
}

extension ScopeImage {
    var picture: CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }
}

/// Takes the scrolling over a view, one step for each swipe or notch. SwiftUI has no way to hear it.
private struct ScrollSteps: NSViewRepresentable {
    let step: (Int) -> Void

    final class Catcher: NSView {
        var step: (Int) -> Void = { _ in }
        private var monitor: Any?
        private var travel: CGFloat = 0
        /// Whether this swipe has turned the page, or began elsewhere.
        private var isDone = true
        private var lastScroll: TimeInterval = 0

        /// Clicks are for what lies above.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated { self?.take(event) ?? false } ? nil : event
            }
        }

        private func take(_ event: NSEvent) -> Bool {
            guard event.window === window, window?.attachedSheet == nil, !isHiddenOrHasHiddenAncestor,
                  bounds.contains(convert(event.locationInWindow, from: nil)) else { return false }
            let delta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) ? event.scrollingDeltaY : event.scrollingDeltaX
            guard event.hasPreciseScrollingDeltas else {
                // A quick turn of the wheel goes on by one, or no one could stop at the view they want.
                if delta != 0, event.timestamp - lastScroll > 0.15 { step(delta < 0 ? 1 : -1) }
                lastScroll = event.timestamp
                return true
            }
            if event.phase == .began { (travel, isDone) = (0, false) }
            guard event.momentumPhase.isEmpty, !isDone else { return true }
            travel += delta
            if abs(travel) > 30 {
                isDone = true
                step(travel < 0 ? 1 : -1)
            }
            return true
        }
    }

    func makeNSView(context: Context) -> Catcher {
        let view = Catcher()
        view.step = step
        return view
    }

    func updateNSView(_ view: Catcher, context: Context) { view.step = step }
}
