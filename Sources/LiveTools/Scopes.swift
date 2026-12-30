import Foundation
import Words

/// The ways to draw the light and the colors of a picture.
public enum ScopeKind: String, Codable, CaseIterable, Sendable {
    /// How many pixels have each level.
    case histogram = "Histogram"
    /// The levels at each place from left to right, so that one sees where it is bright or dark.
    case waveform = "Waveform"
    /// The same for red, green and blue beside each other. A cast shows as steps between them.
    case parade = "RGB Parade"
    /// Hue as a direction and saturation as the distance from the middle.
    case vectorscope = "Vectorscope"
    /// How much of the picture is in each of eleven steps from black to white.
    case zones = "Zones"

    /// Without the cases that no one can go on to: after the last comes the first.
    public func next(_ steps: Int = 1) -> ScopeKind {
        let all = Self.allCases, now = all.firstIndex(of: self) ?? 0
        return all[((now + steps) % all.count + all.count) % all.count]
    }
}

/// Which part of the picture is measured.
public enum MeterArea: String, Codable, CaseIterable, Sendable {
    case whole = "Whole Picture", center = "Center", crop = "Inside the Crop", focus = "Around the Focus Point"

    /// The middle of the picture, about as large as the camera's own center meter.
    public static let middle = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)

    /// A focus area with some room, because the area alone is smaller than what is in focus.
    public static func around(_ focus: CGRect) -> CGRect {
        let width = max(focus.width * 1.6, 0.12), height = max(focus.height * 1.6, 0.16)
        return CGRect(x: focus.midX - width / 2, y: focus.midY - height / 2, width: width, height: height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// The part to measure, as fractions of the picture on screen. Nil for all of it, also where there is no crop or focus point.
    /// - Parameter size: the shape of the picture on screen.
    public func part(of size: CGSize, crop: FrameRatio?, focus: [CGRect]) -> CGRect? {
        switch self {
        case .whole: return nil
        case .center: return Self.middle
        case .crop:
            guard let crop, crop.value != nil, size.width > 0, size.height > 0 else { return nil }
            let inside = crop.frame(in: size)
            return CGRect(x: inside.minX / size.width, y: inside.minY / size.height, width: inside.width / size.width, height: inside.height / size.height)
        case .focus:
            // A face that is followed can come with several frames.
            guard let first = focus.first else { return nil }
            return Self.around(focus.dropFirst().reduce(first) { $0.union($1) })
        }
    }
}

/// A place on the picture whose light and color are always read.
public struct MeterPoint: Codable, Equatable, Identifiable, Sendable {
    public static let most = 4

    /// Counted from 0, for A to D.
    public var id: Int
    /// As fractions of the picture on screen, from its top left.
    public var x: Double, y: Double

    public init(id: Int, x: Double, y: Double) { (self.id, self.x, self.y) = (id, x, y) }

    public var letter: String { String(UnicodeScalar(UInt8(65 + min(max(id, 0), 25)))) }
    public var place: CGPoint { CGPoint(x: x, y: y) }
}

/// How the light and the colors are drawn, the same for the live view and for photos.
public struct ScopeChoices: Codable, Equatable, Sendable {
    public enum Channels: String, Codable, CaseIterable, Sendable {
        case together = "Colors and Brightness", brightness = "Brightness", apart = "Each Color on Its Own"
    }

    public var kind = ScopeKind.histogram
    public var channels = Channels.together
    /// Makes small amounts taller, to find a few blown pixels.
    public var liftsSmall = false
    public var waveHasColors = true
    /// How much of the vectorscope's middle is shown. Most photos are far from its edge.
    public var zoom = 2
    public var showsSkinLine = true
    public var area = MeterArea.whole
    public private(set) var points: [MeterPoint] = []
    /// The zone that is marked on the picture.
    public var zone: Int?

    public static let zooms = [1, 2, 4]

    public init() {}

    /// Choices saved by an older version lack the newer ones.
    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ standard: Value) -> Value {
            (try? saved.decodeIfPresent(Value.self, forKey: key)) ?? standard
        }
        kind = read(.kind, kind)
        channels = read(.channels, channels)
        liftsSmall = read(.liftsSmall, liftsSmall)
        waveHasColors = read(.waveHasColors, waveHasColors)
        let near = read(.zoom, zoom)
        if Self.zooms.contains(near) { zoom = near }
        showsSkinLine = read(.showsSkinLine, showsSkinLine)
        area = read(.area, area)
        for point in read(.points, points) where (0..<MeterPoint.most).contains(point.id) && !points.contains(where: { $0.id == point.id }) { points.append(point) }
        // A marked zone is for a moment and does not come back with the next launch.
    }

    public func encode(to encoder: Encoder) throws {
        var saved = encoder.container(keyedBy: CodingKeys.self)
        try saved.encode(kind, forKey: .kind)
        try saved.encode(channels, forKey: .channels)
        try saved.encode(liftsSmall, forKey: .liftsSmall)
        try saved.encode(waveHasColors, forKey: .waveHasColors)
        try saved.encode(zoom, forKey: .zoom)
        try saved.encode(showsSkinLine, forKey: .showsSkinLine)
        try saved.encode(area, forKey: .area)
        try saved.encode(points, forKey: .points)
    }

    private enum CodingKeys: String, CodingKey { case kind, channels, liftsSmall, waveHasColors, zoom, showsSkinLine, area, points }

    public var canAddPoint: Bool { points.count < MeterPoint.most }

    /// The levels to mark on the picture. Only the zones have them.
    public var markedLevels: ClosedRange<Int>? { kind == .zones ? zone.map(PhotoTones.levels) : nil }

    /// Takes the first free letter, and returns nil once all are placed.
    @discardableResult public mutating func addPoint(at place: CGPoint) -> Int? {
        guard let id = (0..<MeterPoint.most).first(where: { id in !points.contains { $0.id == id } }) else { return nil }
        points.append(MeterPoint(id: id, x: Self.inside(place.x), y: Self.inside(place.y)))
        points.sort { $0.id < $1.id }
        return id
    }

    public mutating func movePoint(_ id: Int, to place: CGPoint) {
        guard let index = points.firstIndex(where: { $0.id == id }) else { return }
        (points[index].x, points[index].y) = (Self.inside(place.x), Self.inside(place.y))
    }

    public mutating func removePoint(_ id: Int) { points.removeAll { $0.id == id } }
    public mutating func removePoints() { points.removeAll() }

    private static func inside(_ value: Double) -> Double { min(max(value, 0), 1) }
}

/// Light in the terms of photographers.
public enum Light {
    /// Stops above or below middle gray, worked out from a level between 0 and 255. The picture on screen has been given its
    /// contrast by the camera, so in the scene itself the steps can be smaller or larger.
    public static func stops(_ level: Double) -> Double { log2(linear(max(level, 1)) / 0.18) }

    static func linear(_ level: Double) -> Double {
        let part = min(max(level / 255, 0), 1)
        return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
    }

    /// The level between 0 and 255 that lies so many stops from middle gray.
    public static func level(at stops: Double) -> Double {
        let part = min(0.18 * pow(2, stops), 1)
        // The rule below misses white by a hair, because 1.055 - 0.055 is not quite 1 here.
        if part == 1 { return 255 }
        return 255 * (part <= 0.0031308 ? part * 12.92 : 1.055 * pow(part, 1 / 2.4) - 0.055)
    }

    /// "+1.3", "−0.7" or "0".
    public static func text(_ stops: Double) -> String {
        let tenths = Int((stops * 10).rounded())
        return tenths == 0 ? "0" : "\(tenths > 0 ? "+" : "−")\(abs(tenths) / 10).\(abs(tenths) % 10)"
    }
}

extension Patch {
    public init(_ red: Double, _ green: Double, _ blue: Double) { self.init(red: red, green: green, blue: blue) }

    /// From 0 to 255, with the weights that every brightness here has.
    public var level: Double { (red * 54 + green * 183 + blue * 19) / 256 }
    public var stops: Double { Light.stops(level) }

    /// Blue-yellow and red-green, each from about -128 to 128, as they are on a vectorscope.
    public var chroma: (blue: Double, red: Double) { Chroma.of(red, green, blue) }
}

enum Chroma {
    /// The rules for HD video, which vectorscopes have too.
    @inline(__always) static func of(_ red: Double, _ green: Double, _ blue: Double) -> (blue: Double, red: Double) {
        let bright = red * 0.2126 + green * 0.7152 + blue * 0.0722
        return ((blue - bright) / 1.8556, (red - bright) / 1.5748)
    }
}

/// Where the grays and whites of a picture lean to, which is what gives away a wrong white balance.
public struct GrayLean: Equatable, Sendable {
    /// The part of the picture that is close to gray, from 0 to 1.
    public let share: Double
    /// In levels of 255. Above zero is warm.
    public let warmth: Double
    /// Above zero is green, below is magenta.
    public let green: Double

    /// A colorful picture has no grays that could tell anything.
    public var isKnown: Bool { share >= 0.01 }

    public var text: String {
        guard isKnown else { return loc("No grays") }
        let (warm, tint) = (Int(warmth.rounded()), Int(green.rounded()))
        let parts = [warm == 0 ? nil : "\(abs(warm)) \(warm > 0 ? "warm" : "cool")", tint == 0 ? nil : "\(abs(tint)) \(tint > 0 ? "green" : "magenta")"]
        return parts.compactMap { $0 }.isEmpty ? loc("Neutral") : parts.compactMap { $0 }.joined(separator: ", ")
    }
}

/// What someone wants to know about a picture. Nothing else is worked out.
public struct ScopeWish: Equatable, Sendable {
    public var kind = ScopeKind.histogram
    public var waveHasColors = true
    public var zoom = 1
    /// As fractions of the picture on screen. Nil for all of it.
    public var area: CGRect?
    public var points: [CGPoint] = []
    /// How the picture is turned on screen, if its pixels are not.
    public var turn = LiveTurn.none

    public init(_ choices: ScopeChoices = ScopeChoices(), area: CGRect? = nil, turn: LiveTurn = .none) {
        kind = choices.kind
        waveHasColors = choices.waveHasColors
        zoom = choices.zoom
        points = choices.points.map(\.place)
        (self.area, self.turn) = (area, turn)
    }
}

/// A drawing of the measurement. Red, green, blue and opacity, multiplied already, on nothing.
public struct ScopeImage: Equatable, Sendable {
    public let width: Int, height: Int
    public let bytes: [UInt8]
}

/// Everything that was measured in one picture.
public struct ScopeReading: Sendable {
    /// What was asked for. By the time it is drawn, someone may want something else.
    public let wish: ScopeWish
    public let tones: PhotoTones
    public let grays: GrayLean
    /// For the kinds that are not drawn from the tones alone.
    public let image: ScopeImage?
    /// In the order of the points that were asked for.
    public let patches: [Patch]

    public init(of pixels: PhotoPixels, _ wish: ScopeWish) {
        self.wish = wish
        let area = wish.area.map { pixels.part(wish.turn.sent($0)) } ?? pixels
        tones = PhotoTones(of: area)
        let (grays, image) = Self.walk(area, wish)
        (self.grays, self.image) = (grays, image)
        patches = wish.points.map {
            let place = wish.turn.sent($0)
            return pixels.patch(at: (place.x, place.y), radius: pixels.spotRadius)
        }
    }

    // MARK: One walk through the pixels

    /// More would not change the drawing.
    private static let samples = 1_500_000
    static let levels = 256, columns = 256
    /// How wide each color is in the drawing, and what is between them.
    public static let paradeColumns = 96, paradeGap = 6

    private static func walk(_ pixels: PhotoPixels, _ wish: ScopeWish) -> (GrayLean, ScopeImage?) {
        let step = max(1, Int((Double(pixels.width * pixels.height) / Double(samples)).squareRoot()))
        let planes: Int, across: Int
        switch wish.kind {
        case .histogram, .zones: (planes, across) = (0, 0)
        case .waveform: (planes, across) = (wish.waveHasColors ? 3 : 1, columns)
        case .parade: (planes, across) = (3, paradeColumns)
        case .vectorscope: (planes, across) = (1, 0)
        }
        let places = across == 0 ? nil : Places(pixels.width, pixels.height, across, wish.turn)
        let near = Chroma.scale * Double(wish.zoom)
        // Up close a coarser grid, because 8-bit colors do not reach every cell of a fine one.
        let size = wish.zoom > 2 ? 128 : 256, middle = size / 2
        let grid = Grid(near * Double(size) / 256)
        let parts = pixels.inBands { rows -> (counts: [UInt32], grays: [Int]) in
            var counts = [UInt32](repeating: 0, count: wish.kind == .vectorscope ? size * size : planes * across * levels), grays = [0, 0, 0, 0, 0]
            counts.withUnsafeMutableBufferPointer { counts in
                grays.withUnsafeMutableBufferPointer { grays in
                    @inline(__always) func gray(_ r: Int, _ g: Int, _ b: Int) {
                        grays[4] += 1
                        // Near black and at white, nothing can be said about a color any more.
                        guard max(r, g, b) - min(r, g, b) <= 26, g >= 40, max(r, g, b) <= 250 else { return }
                        grays[0] += r
                        grays[1] += g
                        grays[2] += b
                        grays[3] += 1
                    }
                    switch wish.kind {
                    case .histogram, .zones:
                        pixels.visit(rows, every: step) { _, _, r, g, b in gray(r, g, b) }
                    case .waveform where !wish.waveHasColors:
                        pixels.visit(rows, every: step) { x, y, r, g, b in
                            gray(r, g, b)
                            counts[places!.column(x, y) * levels + (r * 54 + g * 183 + b * 19) >> 8] += 1
                        }
                    case .waveform, .parade:
                        let plane = across * levels
                        pixels.visit(rows, every: step) { x, y, r, g, b in
                            gray(r, g, b)
                            let start = places!.column(x, y) * levels
                            counts[start + r] += 1
                            counts[plane + start + g] += 1
                            counts[2 * plane + start + b] += 1
                        }
                    case .vectorscope:
                        pixels.visit(rows, every: step) { _, _, r, g, b in
                            gray(r, g, b)
                            var (x, y) = grid.cell(r, g, b)
                            let far = x * x + y * y
                            if far >= (middle - 1) * (middle - 1) {
                                // What is beyond the shown part is counted at its edge, so that it does not vanish.
                                let part = Double(middle - 2) / Double(far).squareRoot()
                                (x, y) = (Int((Double(x) * part).rounded()), Int((Double(y) * part).rounded()))
                            }
                            counts[(middle - 1 - y) * size + middle + x] += 1
                        }
                    }
                }
            }
            return (counts, grays)
        }
        var counts = parts[0].counts, sums = parts[0].grays
        for part in parts.dropFirst() {
            counts.withUnsafeMutableBufferPointer { all in part.counts.withUnsafeBufferPointer { part in for index in all.indices { all[index] += part[index] } } }
            for index in sums.indices { sums[index] += part.grays[index] }
        }
        let (all, count) = (Double(max(1, sums[4])), Double(max(1, sums[3])))
        let (red, green, blue) = (Double(sums[0]) / count, Double(sums[1]) / count, Double(sums[2]) / count)
        let grays = GrayLean(share: Double(sums[3]) / all, warmth: (red - blue) / 2, green: green - (red + blue) / 2)
        switch wish.kind {
        case .histogram, .zones: return (grays, nil)
        case .waveform, .parade: return (grays, wave(counts, planes, across, all / Double(across), isParade: wish.kind == .parade))
        case .vectorscope: return (grays, vectors(counts, size, all, near * Double(size) / 256))
        }
    }

    /// Finds the cell of a color, counted from the middle to the right and up, in whole numbers because it is asked for every pixel.
    private struct Grid {
        private let across: (r: Int, g: Int, b: Int), up: (r: Int, g: Int, b: Int)

        init(_ near: Double) {
            func whole(_ value: Double) -> Int { Int((value * near * 65_536).rounded()) }
            func cell(_ r: Double, _ g: Double, _ b: Double) -> (blue: Double, red: Double) { Chroma.of(r, g, b) }
            let (r, g, b) = (cell(1, 0, 0), cell(0, 1, 0), cell(0, 0, 1))
            // Gray has to stay exactly in the middle, so the last number is what is left to zero.
            across = (whole(r.blue), whole(g.blue), -whole(r.blue) - whole(g.blue))
            up = (-whole(g.red) - whole(b.red), whole(g.red), whole(b.red))
        }

        @inline(__always) func cell(_ r: Int, _ g: Int, _ b: Int) -> (Int, Int) {
            ((r * across.r + g * across.g + b * across.b) >> 16, (r * up.r + g * up.g + b * up.b) >> 16)
        }
    }

    /// How brightly a cell is lit. Asked for once per number, because most cells have only a few pixels.
    private struct Glow {
        private let table: [Double], rule: (Double) -> Double
        init(_ rule: @escaping (Double) -> Double) { (table, self.rule) = ((0..<512).map { rule(Double($0)) }, rule) }
        func light(_ count: UInt32) -> Double { count < 512 ? table[Int(count)] : rule(Double(count)) }
    }

    /// Which column of the drawing a pixel belongs to, as the picture is turned on screen.
    private final class Places: Sendable {
        private let isSideways: Bool
        private let list: [UInt8]

        init(_ width: Int, _ height: Int, _ columns: Int, _ turn: LiveTurn) {
            isSideways = turn.isSideways
            let length = isSideways ? height : width, isBackward = turn == .right || turn == .half
            list = (0..<length).map { UInt8((isBackward ? length - 1 - $0 : $0) * columns / length) }
        }

        @inline(__always) func column(_ x: Int, _ y: Int) -> Int { list.withUnsafeBufferPointer { Int($0[isSideways ? y : x]) } }
    }

    // MARK: Drawing

    /// Red, green and blue light that adds up to white. Each can be told from the others on black.
    public static let red = (255.0, 69.0, 58.0), green = (48.0, 209.0, 88.0), blue = (64.0, 132.0, 255.0)
    private static let white = (244.0, 245.0, 246.0)

    /// - Parameter each: how many samples a column has.
    private static func wave(_ counts: [UInt32], _ planes: Int, _ across: Int, _ each: Double, isParade: Bool) -> ScopeImage {
        let width = isParade ? 3 * across + 2 * paradeGap : across
        var bytes = [UInt8](repeating: 0, count: width * levels * 4)
        let colors = planes == 1 ? [white] : [red, green, blue]
        // A single pixel is still seen, and an even surface is not brighter than the rest by far.
        let glow = Glow { min(1, pow($0 / each * 26, 0.6) * 0.95 + 0.05) }
        bytes.withUnsafeMutableBufferPointer { bytes in
            for plane in 0..<planes {
                let color = colors[plane], shift = isParade ? plane * (across + paradeGap) : 0
                for column in 0..<across {
                    let start = (plane * across + column) * levels
                    for level in 0..<levels where counts[start + level] > 0 {
                        add(color, glow.light(counts[start + level]), to: bytes, ((levels - 1 - level) * width + shift + column) * 4)
                    }
                }
            }
        }
        return ScopeImage(width: width, height: levels, bytes: bytes)
    }

    /// Every place in its own color, so that no one has to know the directions by heart.
    private static func vectors(_ counts: [UInt32], _ size: Int, _ all: Double, _ near: Double) -> ScopeImage {
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let counts = softened(counts, size)
        bytes.withUnsafeMutableBufferPointer { bytes in
            for y in 0..<size {
                for x in 0..<size where counts[y * size + x] > 0 {
                    let blue = (Double(x - size / 2) + 0.5) / near, red = (Double(size / 2 - y) - 0.5) / near
                    // A single pixel is still seen, and fades out around it.
                    let count = Double(counts[y * size + x]) / 256, light = min(1, pow(count / all * 2500, 0.45) * 0.88 + min(1, count) * 0.12)
                    add(Chroma.color(blue, red), light, to: bytes, (y * size + x) * 4)
                }
            }
        }
        return ScopeImage(width: size, height: size, bytes: bytes)
    }

    /// Spreads each count over its neighbors, 256 parts for each. The 8-bit colors fall on some cells twice and on others not
    /// at all, which would look like cracks.
    static func softened(_ counts: [UInt32], _ size: Int) -> [UInt32] {
        func pass(_ cells: [UInt32], along step: Int, across: Int) -> [UInt32] {
            var to = [UInt32](repeating: 0, count: cells.count)
            to.withUnsafeMutableBufferPointer { to in
                cells.withUnsafeBufferPointer { cells in
                    for line in 0..<size {
                        let start = line * across
                        func from(_ place: Int) -> UInt32 { place >= 0 && place < size ? cells[start + place * step] : 0 }
                        for place in 0..<size {
                            to[start + place * step] = from(place - 2) + from(place + 2) + 4 * (from(place - 1) + from(place + 1)) + 6 * from(place)
                        }
                    }
                }
            }
            return to
        }
        return pass(pass(counts, along: 1, across: size), along: size, across: 1)
    }

    @inline(__always) private static func add(_ color: (Double, Double, Double), _ light: Double, to bytes: UnsafeMutableBufferPointer<UInt8>, _ place: Int) {
        let r = min(255, Double(bytes[place]) + color.0 * light), g = min(255, Double(bytes[place + 1]) + color.1 * light)
        let b = min(255, Double(bytes[place + 2]) + color.2 * light)
        (bytes[place], bytes[place + 1], bytes[place + 2]) = (UInt8(r), UInt8(g), UInt8(b))
        bytes[place + 3] = UInt8(max(r, g, b))
    }
}

extension Chroma {
    /// From color differences to cells of the drawing at zoom 1. The strongest colors there are just fit in.
    static let scale = 0.82

    /// A light color of this hue, stronger further out.
    static func color(_ blue: Double, _ red: Double) -> (Double, Double, Double) {
        let far = (blue * blue + red * red).squareRoot(), reach = min(1, far / 24) * 120 / max(far, 0.001)
        let (b, r) = (blue * reach, red * reach), base = 150.0
        func limited(_ value: Double) -> Double { min(max(value, 0), 255) }
        return (limited(base + 1.5748 * r), limited(base - 0.4681 * r - 0.1873 * b), limited(base + 1.8556 * b))
    }
}

/// The fixed marks of a vectorscope. Places count from its middle, 1 being its edge, right and up.
public enum VectorMarks {
    public struct Target: Sendable {
        public let name: String
        public let color: (red: Double, green: Double, blue: Double)
        public let place: CGPoint
    }

    /// Where a color lies.
    public static func place(_ patch: Patch, zoom: Int) -> CGPoint {
        let chroma = patch.chroma, near = Chroma.scale * Double(zoom) / 128
        return CGPoint(x: chroma.blue * near, y: chroma.red * near)
    }

    /// The six colors of a test chart, at three quarters of the strongest there are.
    public static func targets(zoom: Int) -> [Target] {
        let all: [(String, Double, Double, Double)] = [("R", 1, 0, 0), ("Y", 1, 1, 0), ("G", 0, 1, 0), ("C", 0, 1, 1), ("B", 0, 0, 1), ("M", 1, 0, 1)]
        return all.map { name, r, g, b in
            Target(name: name, color: (r, g, b), place: place(Patch(r * 191, g * 191, b * 191), zoom: zoom))
        }
    }

    /// The direction and the strength of the color at a place, in degrees and as a part of the strongest that video allows.
    public static func color(at place: CGPoint, zoom: Int) -> (degrees: Int, strength: Double) {
        let turn = atan2(place.y, place.x) * 180 / .pi
        return (Int((turn < 0 ? turn + 360 : turn).rounded()) % 360, (place.x * place.x + place.y * place.y).squareRoot() / Double(zoom) / Chroma.scale)
    }

    /// Skin of every tone lies close to this direction, because the blood below it has the same color. Counted from the right, against the clock.
    public static let skinAngle = 123.0
    /// How far a face in good light is usually off, to both sides.
    public static let skinWidth = 10.0
}

// MARK: Zones

extension PhotoTones {
    public static let zones = 11

    /// Black is 0, middle gray 5 and white 10, in even steps of brightness.
    public static func levels(of zone: Int) -> ClosedRange<Int> {
        let low = zone <= 0 ? 0 : Int(((Double(zone) - 0.5) * 25.5).rounded(.up)), high = zone >= 10 ? 255 : Int(((Double(zone) + 0.5) * 25.5).rounded(.up)) - 1
        return low...max(low, high)
    }

    /// The part of the picture in each zone, from 0 to 1.
    public var zoneShares: [Double] {
        let all = Double(max(1, brightness.reduce(0, +)))
        return (0..<Self.zones).map { Double(brightness[Self.levels(of: $0)].reduce(0, +)) / all }
    }

    /// The level that this part of the picture stays below, or at.
    public func level(at part: Double) -> Int {
        let wanted = Double(brightness.reduce(0, +)) * part
        var sum = 0
        for (level, count) in brightness.enumerated() {
            sum += count
            if sum > 0, Double(sum) >= wanted { return level }
        }
        return 255
    }

    /// How far the middle of the picture's levels is from middle gray.
    public var middle: Double { Light.stops(Double(level(at: 0.5))) }

    /// Stops between the darkest and the brightest parts. One pixel in a hundred is left out at both ends, because a speck says nothing.
    public var contrast: Double { Light.stops(Double(level(at: 0.99))) - Light.stops(Double(level(at: 0.01))) }

    /// The part of each color that is at the limit or above.
    public func blownColors(at limits: ToneLimits) -> (red: Double, green: Double, blue: Double) {
        func part(_ list: [Int]) -> Double { Double(list[limits.highlightLevel...].reduce(0, +)) / Double(max(1, list.reduce(0, +))) }
        return (part(red), part(green), part(blue))
    }

    /// The part of each color that is at the limit or below.
    public func blockedColors(at limits: ToneLimits) -> (red: Double, green: Double, blue: Double) {
        func part(_ list: [Int]) -> Double { Double(list[...limits.shadowLevel].reduce(0, +)) / Double(max(1, list.reduce(0, +))) }
        return (part(red), part(green), part(blue))
    }
}
