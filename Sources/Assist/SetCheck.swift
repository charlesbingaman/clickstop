import Foundation
import Library
import Words

/// How a photo differs from the approved one of the same set: the camera, the light, the color, and what stands where.
public struct SetCheck: Codable, Equatable, Sendable {
    public enum Change: String, Codable, CaseIterable, Sendable {
        case camera, light, color, things
    }

    /// One thing that is different, in words.
    public struct Finding: Codable, Equatable, Sendable {
        public var change: Change
        /// "Left side darker", for a line of text.
        public var words: String
        /// Where to look, if it is not the whole photo. In parts of the photo.
        public var areas: [PhotoFacts.Area] = []
        /// How far beyond the limit it is. 1 is just noticeable.
        public var weight: Double
    }

    /// Strongest first.
    public var findings: [Finding] = []
    /// False if the photo shows something else, so that nothing can be said.
    public var isSameSet = true
    /// Another product on the same set, for example. Then its place says nothing, but the camera and the light still do.
    public var isSameSubject = true
    public var move = CameraMove()
    /// How much lighter the photo is, in stops. Negative is darker.
    public var stops = 0.0

    public init() {}

    /// How small a change is still mentioned.
    public enum Care: String, Codable, CaseIterable, Sendable {
        case relaxed = "Large Changes", normal = "Clear Changes", strict = "Small Changes"

        var factor: Double { [.relaxed: 2, .normal: 1, .strict: 0.5][self]! }
    }

    /// The long side that the pictures should have.
    public static let pixels = 768

    // MARK: Comparing

    /// - Parameters:
    ///   - moving: places that may look different, such as people, in either photo.
    ///   - expected: how many stops lighter the photo has to be because of other camera settings.
    public static func compare(_ photo: Plate, to reference: Plate, moving: [PhotoFacts.Area] = [], expected: Double = 0,
                               watching: Set<Change> = Set(Change.allCases), care: Care = .normal) -> SetCheck {
        var check = SetCheck()
        guard photo.width == reference.width, photo.height == reference.height, photo.width > 64, photo.height > 64 else {
            check.isSameSet = false
            return check
        }
        let move = CameraMove.between(reference.tones, photo.tones)
        var blocks = Blocks(photo, reference, move, moving)
        switch blocks.common {
        case .all: check.move = move
        case .surroundings:
            check.move = move
            check.isSameSubject = false
        case .backdrop:
            // Nothing fits, so the pictures were laid over each other by chance. A plain backdrop still shows the light.
            blocks = Blocks(photo, reference, CameraMove(), moving)
            check.isSameSubject = false
        case .nothing:
            check.isSameSet = false
            return check
        }
        let limit = care.factor
        if watching.contains(.camera), let finding = Self.camera(check.move, limit) { check.findings.append(finding) }
        let light = blocks.light
        check.stops = light.stops
        if watching.contains(.light), let finding = Self.light(light, expected, limit) { check.findings.append(finding) }
        if watching.contains(.color), let finding = Self.color(light, limit) { check.findings.append(finding) }
        if watching.contains(.things), check.isSameSubject, let finding = blocks.things(limit) { check.findings.append(finding) }
        check.findings.sort { $0.weight > $1.weight }
        return check
    }

    private static func camera(_ move: CameraMove, _ limit: Double) -> Finding? {
        let weight = move.size / (0.004 * limit)
        guard weight > 1 else { return nil }
        var words: [String] = []
        let shift = hypot(move.x, move.y)
        if shift > 0.002 * limit {
            // The camera went the other way than the picture.
            let across = move.x > 0 ? loc("left") : loc("right"), down = move.y > 0 ? loc("up") : loc("down")
            let sides = [abs(move.x) > shift * 0.38 ? across : nil, abs(move.y) > shift * 0.38 ? down : nil].compactMap { $0 }
            words.append(loc("\(percent(shift)) of the frame to the \(both(sides))").replacingOccurrences(of: "to the up", with: "up").replacingOccurrences(of: "to the down", with: "down"))
        }
        // The picture turns against the camera.
        if abs(move.turn) > 0.12 * limit { words.append("\(tenths(abs(move.turn)))° \(move.turn > 0 ? loc("counterclockwise") : loc("clockwise"))") }
        if abs(move.scale - 1) > 0.004 * limit { words.append(move.scale > 1 ? loc("\(percent(move.scale - 1)) closer") : loc("\(percent(1 - move.scale)) farther away")) }
        return Finding(change: .camera, words: words.isEmpty ? loc("Camera moved slightly") : loc("Camera moved \(words.joined(separator: ", "))"), weight: weight)
    }

    private static func light(_ light: Light, _ expected: Double, _ limit: Double) -> Finding? {
        let off = light.stops - expected
        let uneven = light.zones.map { max($0.darker, $0.lighter) } ?? 0
        // One of several lights changes one side more than the other.
        if uneven > 0.35 * limit, let zones = light.zones {
            let isDarker = zones.darker >= zones.lighter
            let area = isDarker ? zones.darkest : zones.lightest
            let amount = abs((isDarker ? -zones.darker : zones.lighter) + off)
            let words = isDarker ? loc("\(area.name) is \(stops(amount)) darker. A light may not have fired") : loc("\(area.name) is \(stops(amount)) lighter")
            if (isDarker ? -zones.darker + off < 0 : zones.lighter + off > 0) {
                return Finding(change: .light, words: words, areas: [area.area], weight: uneven / (0.35 * limit))
            }
        }
        guard abs(off) > 0.25 * limit else { return nil }
        var words = "\(stops(abs(off))) \(off < 0 ? loc("darker") : loc("lighter"))"
        if off < -0.8 { words += loc(". A light may not have fired") }
        return Finding(change: .light, words: words, weight: abs(off) / (0.25 * limit))
    }

    private static func color(_ light: Light, _ limit: Double) -> Finding? {
        let (warmth, tint) = (light.warmth, light.tint)
        let weight = max(abs(warmth) / (0.12 * limit), abs(tint) / (0.08 * limit))
        guard weight > 1 else { return nil }
        let words = [abs(warmth) > 0.12 * limit ? (warmth > 0 ? loc("warmer") : loc("cooler")) : nil, abs(tint) > 0.08 * limit ? (tint > 0 ? loc("greener") : loc("more magenta")) : nil]
        return Finding(change: .color, words: loc("Colors are \(both(words.compactMap { $0 }))"), weight: weight)
    }

    // MARK: Words

    static func percent(_ part: Double) -> String { part >= 0.02 ? "\(Int((part * 100).rounded()))%" : "\(tenths(part * 100))%" }

    static func tenths(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded >= 10 || rounded == rounded.rounded() ? "\(Int(rounded.rounded()))" : "\(rounded)"
    }

    /// In thirds, as cameras count.
    static func stops(_ value: Double) -> String {
        let thirds = max(1, Int((value * 3).rounded())), whole = thirds / 3
        let rest = ["", "⅓", "⅔"][thirds % 3]
        return "\(whole == 0 ? "" : "\(whole)")\(rest) \(thirds <= 3 ? loc("stop") : loc("stops"))"
    }
}

/// What is known about the light, from the places that show the same thing in both photos.
struct Light {
    /// Of the whole picture.
    var stops = 0.0
    /// More red than blue, in stops.
    var warmth = 0.0
    /// More green than the rest, in stops.
    var tint = 0.0
    /// How the light falls differently, apart from being lighter or darker as a whole.
    var zones: (darker: Double, darkest: Zone, lighter: Double, lightest: Zone)?

    struct Zone {
        let column, row: Int
        static let columns = 3, rows = 3

        var name: String {
            switch (column, row) {
            case (1, 1): return loc("The middle")
            case (1, 0): return loc("The top")
            case (1, 2): return loc("The bottom")
            default: return loc(key: "The \(row == 0 ? "top " : row == 2 ? "bottom " : "")\(column == 0 ? "left" : "right")\(row == 1 ? " side" : "")")
            }
        }

        var area: PhotoFacts.Area {
            PhotoFacts.Area(x: Double(column) / Double(Self.columns), y: Double(row) / Double(Self.rows), width: 1 / Double(Self.columns), height: 1 / Double(Self.rows))
        }
    }
}

/// The two photos in small squares, laid over each other.
struct Blocks {
    static let side = 16

    struct Block {
        /// How alike the shapes are, from -1 to 1. Nil where there is nothing to see in either.
        var likeness: Double?
        /// In stops, for red, green and blue. Nil where it is too dark or too bright to tell.
        var gain: (Double, Double, Double)?
        var isMoving = false
        /// How strong the shapes are in the photo and in the reference.
        var detail: (Double, Double) = (0, 0)
    }

    let columns, rows: Int
    private(set) var all: [Block]
    private let size: (width: Double, height: Double)

    init(_ photo: Plate, _ reference: Plate, _ move: CameraMove, _ moving: [PhotoFacts.Area]) {
        let side = Self.side
        (columns, rows) = (photo.width / side, photo.height / side)
        size = (Double(photo.width), Double(photo.height))
        all = Array(repeating: Block(), count: columns * rows)
        let map = move.map(width: photo.width, height: photo.height)
        let (old, new) = (reference.tones, photo.tones)
        let layers = [(reference.red, Layer(width: photo.width, height: photo.height, values: photo.red)),
                      (reference.green, Layer(width: photo.width, height: photo.height, values: photo.green)),
                      (reference.blue, Layer(width: photo.width, height: photo.height, values: photo.blue))]
        for row in 0..<rows {
            for column in 0..<columns {
                let index = row * columns + column
                let middle = PhotoFacts.Area(x: Double(column * side) / size.width, y: Double(row * side) / size.height,
                                             width: Double(side) / size.width, height: Double(side) / size.height)
                if moving.contains(where: { $0.touches(middle) }) { all[index].isMoving = true }
                (all[index].likeness, all[index].detail) = Self.likeness(old, new, move, map, column * side, row * side)
                all[index].gain = Self.gain(layers, move, map, column * side, row * side)
            }
        }
    }

    /// Compares the square and a little around it. A shift of a pixel or two, as from focusing, does not count.
    private static func likeness(_ old: Layer, _ new: Layer, _ move: CameraMove, _ map: CameraMove.Map, _ left: Int, _ top: Int) -> (Double?, (Double, Double)) {
        let edge = 4, side = side + 2 * edge
        var a: [Float] = [], places: [(Float, Float)] = []
        a.reserveCapacity(side * side)
        places.reserveCapacity(side * side)
        for y in top - edge..<top - edge + side {
            for x in left - edge..<left - edge + side {
                guard x >= 0, y >= 0, x < old.width, y < old.height else { continue }
                let place = move.place(Float(x), Float(y), map)
                guard place.0 > 3, place.1 > 3, place.0 < Float(new.width - 4), place.1 < Float(new.height - 4) else { continue }
                a.append(old.values[y * old.width + x])
                places.append(place)
            }
        }
        // At the border there may be nothing to compare with.
        guard a.count > side * side / 2 else { return (nil, (0, 0)) }
        let count = Float(a.count), meanA = a.reduce(0, +) / count
        let spreadA = (a.reduce(0) { $0 + ($1 - meanA) * ($1 - meanA) } / count).squareRoot()
        var best = -1.0, spreadB: Float = 0
        for (dx, dy) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (2, 0), (-2, 0), (0, 2), (0, -2)] as [(Float, Float)] {
            var sum: Float = 0, squares: Float = 0, product: Float = 0
            for (i, place) in places.enumerated() {
                let value = new.value(place.0 + dx, place.1 + dy) ?? 0
                sum += value
                squares += value * value
                product += value * a[i]
            }
            let meanB = sum / count, spread = max(squares / count - meanB * meanB, 0).squareRoot()
            if dx == 0, dy == 0 { spreadB = spread }
            // Weak shapes are compared more leniently, because noise takes a larger part of them.
            let likeness = Double((2 * (product / count - meanA * meanB) + 0.0002) / (spreadA * spreadA + spread * spread + 0.0002))
            best = max(best, likeness)
        }
        let detail = (Double(spreadB), Double(spreadA))
        return (max(spreadA, spreadB) > 0.02 ? best : nil, detail)
    }

    private static func gain(_ layers: [([Float], Layer)], _ move: CameraMove, _ map: CameraMove.Map, _ left: Int, _ top: Int) -> (Double, Double, Double)? {
        var gains: [Double] = []
        for (old, new) in layers {
            var sums: (Float, Float) = (0, 0), count: Float = 0
            for y in stride(from: top + 1, to: top + side, by: 3) {
                for x in stride(from: left + 1, to: left + side, by: 3) {
                    let place = move.place(Float(x), Float(y), map)
                    guard let value = new.value(place.0, place.1) else { continue }
                    sums.0 += old[y * new.width + x]
                    sums.1 += value
                    count += 1
                }
            }
            guard count > 8 else { return nil }
            let (a, b) = (Double(sums.0 / count), Double(sums.1 / count))
            // White and black say nothing about how much light there was.
            guard min(a, b) > 0.008, max(a, b) < 0.88 else { return nil }
            gains.append(log2(b / a))
        }
        return (gains[0], gains[1], gains[2])
    }

    // MARK: What is the same

    enum Common { case all, surroundings, backdrop, nothing }

    var common: Common {
        let seen = all.indices.filter { all[$0].likeness != nil && !all[$0].isMoving }
        let other = seen.filter { all[$0].likeness! <= 0.6 }
        if seen.count >= 6, Double(other.count) <= Double(seen.count) * 0.3 { return .all }
        // Another product changes one part of the picture. What stands around it has to fit all the better.
        func edges(_ places: [Int]) -> ClosedRange<Int> {
            // Without the few that lie apart.
            let sorted = places.sorted()
            return sorted.isEmpty ? 0...0 : sorted[sorted.count / 20]...sorted[sorted.count - 1 - sorted.count / 20]
        }
        let across = edges(other.map { $0 % columns }), down = edges(other.map { $0 / columns })
        func isAround(_ index: Int) -> Bool { !across.contains(index % columns) || !down.contains(index / columns) }
        let around = seen.filter(isAround)
        if around.count >= 12, Double(around.count { all[$0].likeness! > 0.6 }) >= Double(around.count) * 0.8 { return .surroundings }
        let plain = all.indices.filter { all[$0].likeness == nil && all[$0].gain != nil && !all[$0].isMoving }
        guard plain.count * 4 >= all.count, let gain = Optional(Self.middle(plain.map { all[$0].gain!.1 })), abs(gain) < 2 else { return .nothing }
        // One backdrop gets lighter or darker as a whole. Two different ones differ from place to place.
        let isEven = Double(plain.count { abs(all[$0].gain!.1 - gain) < 0.5 }) >= Double(plain.count) * 0.8
        let isAlike = abs(Self.middle(plain.map { all[$0].gain!.0 - all[$0].gain!.2 })) < 0.6
        return isEven && isAlike ? .backdrop : .nothing
    }

    // MARK: Light

    /// Places that show the same thing, or nothing at all, in both photos.
    private var steady: [(index: Int, gain: (Double, Double, Double))] {
        all.indices.compactMap { index in
            let block = all[index]
            guard !block.isMoving, block.likeness.map({ $0 > 0.6 }) ?? true, let gain = block.gain else { return nil }
            return (index, gain)
        }
    }

    var light: Light {
        var light = Light()
        let steady = steady
        guard steady.count >= 12 else { return light }
        let tones = steady.map { 0.25 * $0.gain.0 + 0.6 * $0.gain.1 + 0.15 * $0.gain.2 }
        light.stops = Self.middle(tones)
        light.warmth = Self.middle(steady.map { $0.gain.0 - $0.gain.2 })
        light.tint = Self.middle(steady.map { $0.gain.1 - ($0.gain.0 + $0.gain.2) / 2 })
        var zones: [Int: [Double]] = [:]
        for (place, tone) in zip(steady, tones) {
            let column = place.index % columns * Light.Zone.columns / columns, row = place.index / columns * Light.Zone.rows / rows
            zones[row * Light.Zone.columns + column, default: []].append(tone - light.stops)
        }
        // A few squares could be a shadow of something that moved.
        let known = zones.filter { $0.value.count >= max(6, columns * rows / 9 / 5) }.map { (zone: $0.key, tone: Self.middle($0.value)) }.sorted { ($0.tone, $0.zone) < ($1.tone, $1.zone) }
        if known.count >= 4, let first = known.first, let last = known.last {
            func zone(_ index: Int) -> Light.Zone { Light.Zone(column: index % Light.Zone.columns, row: index / Light.Zone.columns) }
            light.zones = (-first.tone, zone(first.zone), last.tone, zone(last.zone))
        }
        return light
    }

    static func middle(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
    }

    // MARK: Things

    /// Where something was added, taken away or moved.
    func things(_ limit: Double) -> SetCheck.Finding? {
        var isChanged = all.map { block -> Bool in
            guard !block.isMoving, let likeness = block.likeness else { return false }
            // Something faint has to look very different before it counts.
            let strength = max(block.detail.0, block.detail.1)
            return likeness < (strength > 0.05 ? 0.45 : 0.2) && strength > 0.03
        }
        var areas: [(count: Int, area: PhotoFacts.Area)] = []
        for start in isChanged.indices where isChanged[start] {
            // Neighbors belong together, also over a corner and one square further, as the inside of a plain thing looks the same.
            var waiting = [start], found: [Int] = []
            isChanged[start] = false
            while let index = waiting.popLast() {
                found.append(index)
                for dy in -2...2 {
                    for dx in -2...2 {
                        let (x, y) = (index % columns + dx, index / columns + dy)
                        guard x >= 0, y >= 0, x < columns, y < rows, isChanged[y * columns + x] else { continue }
                        isChanged[y * columns + x] = false
                        waiting.append(y * columns + x)
                    }
                }
            }
            let xs = found.map { $0 % columns }, ys = found.map { $0 / columns }, side = Double(Self.side)
            areas.append((found.count, PhotoFacts.Area(x: Double(xs.min()!) * side / size.width, y: Double(ys.min()!) * side / size.height,
                                                       width: Double(xs.max()! - xs.min()! + 1) * side / size.width, height: Double(ys.max()! - ys.min()! + 1) * side / size.height)))
        }
        let smallest = max(2, Int((4 * limit).rounded()))
        areas = areas.filter { $0.count >= smallest }.sorted { $0.count > $1.count }
        guard let largest = areas.first else { return nil }
        let words = areas.count == 1 ? loc("Something changed \(largest.area.whereabouts)") : loc("Something changed in \(areas.count) places")
        return SetCheck.Finding(change: .things, words: words, areas: areas.prefix(6).map(\.area), weight: Double(largest.count) / Double(smallest))
    }
}

extension PhotoFacts.Area {
    public func touches(_ other: PhotoFacts.Area) -> Bool {
        x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height
    }

    /// "at the top left"
    public var whereabouts: String {
        let across = centerX < 0.36 ? "left" : centerX > 0.64 ? "right" : "", down = centerY < 0.36 ? "top" : centerY > 0.64 ? "bottom" : ""
        switch (down, across) {
        case ("", ""): return loc("in the middle")
        case ("", _): return loc(key: "on the \(across)")
        case (_, ""): return loc(key: "at the \(down)")
        default: return loc(key: "at the \(down) \(across)")
        }
    }
}
