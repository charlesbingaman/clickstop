import Foundation

/// Joins photos that are focused at different distances into one that is sharp throughout. One photo after the other, in the order they were taken,
/// so the picture can be seen while the camera is still at work.
public final class FocusStack {
    /// The photo that is sharpest at each place, on a grid.
    public struct Map: Sendable, Equatable {
        public let width, height: Int
        /// Which photo. -1 where nothing can be told, as on a plain background.
        public let photo: [Int]
    }

    /// Whether the photos are close enough together, and go far enough.
    public struct Check: Sendable, Equatable {
        /// How much of the contrast in fine detail is left halfway between two photos, from 0.6 to 1. Nil if it cannot be told.
        public var between: Double?
        /// How many photos the same distance needs. Nil if there are enough.
        public var wanted: Int?
        /// The part of all detail that is sharpest in the first and the last photo, and may go on beyond it.
        public var atStart = 0.0, atEnd = 0.0
        /// Whether there is fine detail at all.
        public var hasDetail = false

        public init() {}
    }

    public private(set) var count = 0
    /// Photos that did not fit onto the others, by when they came. They are left out.
    public private(set) var strays: [Int] = []

    private var width = 0, height = 0
    private var best: [Sheet] = []
    /// How strong the detail is that was taken, for each level but the last.
    private var strength: [GrayMap] = []
    /// On the first photo.
    private var last: (gray: GrayMap, move: Move)?
    /// The strength of detail in each cell, photo by photo.
    private var cells: [[Float]] = []
    private var grid = (width: 0, height: 0)
    private static let cell = 16

    public init() {}

    /// - Returns: where it lies on the first one. Nil if it does not fit, and then nothing has changed.
    @discardableResult
    public func add(_ photo: Sheet) -> Move? {
        count += 1
        let gray = Self.even(photo.gray.shrunk(to: Aligner.pixels))
        var move = Move()
        if let last {
            // The neighbor is almost as sharp in the same places, so it is easier to lie on than the first.
            guard photo.width == width, photo.height == height, let step = Aligner.move(from: last.gray, to: gray) else {
                strays.append(count - 1)
                return nil
            }
            move = last.move.then(step)
        } else {
            (width, height) = (photo.width, photo.height)
            grid = (max(width / Self.cell, 1), max(height / Self.cell, 1))
        }
        last = (gray, move)
        let placed = photo.moved(move)
        cells.append(detail(of: placed))
        join(Pyramid(placed, depth: Pyramid.depth(width, height)).levels)
        return move
    }

    /// Without slow changes of brightness, as the light at the edges gets less or more with the focus.
    private static func even(_ gray: GrayMap) -> GrayMap {
        let around = gray.blurred(max(gray.width / 24, 2)), result = GrayMap(gray.width, gray.height), width = gray.width
        let (a, b, target) = (gray.levels, around.levels, result.levels)
        // Around one half, as what is below 0 means that it is not known.
        rows(gray.height) { y in for i in y * width..<(y + 1) * width { target[i] = max(a[i] - b[i] + 0.5, 0) } }
        return result
    }

    private func join(_ levels: [Sheet]) {
        let isFirst = best.isEmpty
        for (number, level) in levels.enumerated() {
            let width = level.width, new = level.pixels
            guard number < levels.count - 1 else {
                // Slow changes are the mean of all. The strongest of them would be the light around things out of focus.
                if isFirst { return best.append(level) }
                let old = best[number].pixels
                for i in 0..<level.count {
                    let part = new[i].w / max(old[i].w + new[i].w, 1e-6), sum = old[i].w + new[i].w
                    old[i] += (new[i] - old[i]) * part
                    old[i].w = sum
                }
                return
            }
            let power = GrayMap(width, level.height), levels = power.levels
            rows(level.height) { y in
                for i in y * width..<(y + 1) * width {
                    // At the edge of a photo that shows less than the first, detail is not to be trusted.
                    let value = new[i], brightness = value.brightness
                    levels[i] = value.w > 0.98 ? brightness * brightness : 0
                }
            }
            let strong = power.blurred(2)
            guard !isFirst else {
                best.append(level)
                strength.append(strong)
                continue
            }
            let old = best[number].pixels, (had, have) = (strength[number].levels, strong.levels)
            rows(level.height) { y in
                for i in y * width..<(y + 1) * width where have[i] > had[i] { (old[i], had[i]) = (new[i], have[i]) }
            }
        }
    }

    /// As it is so far.
    public func picture() -> Sheet? { best.isEmpty ? nil : Pyramid.joined(best) }

    // MARK: Checking

    /// The mean of the squared steps between neighbors, for each cell.
    private func detail(of photo: Sheet) -> [Float] {
        let (pixels, width, height, grid, cell) = (photo.pixels, width, height, grid, Self.cell), sums = Parts<Float>(grid.width * grid.height, 0)
        rows(grid.height) { row in
            for column in 0..<grid.width {
                var sum: Float = 0, isWhole = true
                for y in max(row * cell, 1)..<min((row + 1) * cell, height - 1) {
                    for x in max(column * cell, 1)..<min((column + 1) * cell, width - 1) {
                        let i = y * width + x, level = pixels[i].brightness
                        let edge = 4 * level - pixels[i - 1].brightness - pixels[i + 1].brightness - pixels[i - width].brightness - pixels[i + width].brightness
                        sum += edge * edge
                        if pixels[i].w < 0.98 { isWhole = false }
                    }
                }
                sums[row * grid.width + column] = isWhole ? sum / Float(cell * cell) : 0
            }
        }
        return (0..<grid.width * grid.height).map { sums[$0] }
    }

    /// For each cell the photo where it is sharpest, if there is something to see that comes and goes with the focus.
    private func sharpest() -> [Int] {
        guard cells.count > 1 else { return [] }
        return (0..<grid.width * grid.height).map { cell in
            var most = 0
            var low = Float.infinity
            for photo in cells.indices {
                if cells[photo][cell] > cells[most][cell] { most = photo }
                if cells[photo][cell] > 0 { low = min(low, cells[photo][cell]) }
            }
            let high = cells[most][cell]
            return high > 0.0004 && high > low * 2 ? most : -1
        }
    }

    public func map() -> Map? {
        let photo = sharpest()
        guard !photo.isEmpty else { return nil }
        // A cell that stands alone among others is noise.
        let used = kept, (wide, high) = (grid.width, grid.height)
        return Map(width: wide, height: high, photo: (0..<wide * high).map { i in
            var near: [Int] = []
            for y in max(i / wide - 1, 0)...min(i / wide + 1, high - 1) { for x in max(i % wide - 1, 0)...min(i % wide + 1, wide - 1) where photo[y * wide + x] >= 0 { near.append(photo[y * wide + x]) } }
            guard near.count >= 3, photo[i] >= 0 || near.count >= 5 else { return -1 }
            return used[near.sorted()[near.count / 2]]
        })
    }

    /// The photos that are in the picture, by when they came.
    private var kept: [Int] { (0..<count).filter { !strays.contains($0) } }

    /// How soft it gets halfway between two photos, in pixels of blur (sigma), for what is left of the contrast.
    /// Measured by blurring three real photos as a lens would, in steps: the three agree within 0.04.
    static let softness: [(left: Double, blur: Double)] = [(1, 0), (0.92, 0.3), (0.79, 0.6), (0.71, 1), (0.675, 1.5), (0.63, 2.5), (0.6, 4)]
    /// More blur than this is seen as a soft stripe across the subject.
    static let allowed = 1.0

    static func blur(left: Double) -> Double {
        guard let next = softness.firstIndex(where: { $0.left <= left }), next > 0 else { return left >= 1 ? 0 : softness.last!.blur }
        let (a, b) = (softness[next - 1], softness[next])
        return a.blur + (b.blur - a.blur) * (a.left - left) / (a.left - b.left)
    }

    public func check() -> Check {
        var check = Check()
        let photo = sharpest(), known = photo.indices.filter { photo[$0] >= 0 }, last = cells.count - 1
        guard last > 0, known.count > grid.width * grid.height / 200 else { return check }
        check.hasDetail = true
        func rises(_ cell: Int, from other: Int, to end: Int) -> Bool { cells[end][cell] > cells[other][cell] * 1.15 }
        check.atStart = Double(known.count { photo[$0] == 0 && rises($0, from: 1, to: 0) }) / Double(known.count)
        check.atEnd = Double(known.count { photo[$0] == last && rises($0, from: last - 1, to: last) }) / Double(known.count)
        // How fast sharpness falls off beside its best, as the bend of a curve through three photos.
        var bends = known.compactMap { cell -> Double? in
            let best = photo[cell]
            guard best > 0, best < last else { return nil }
            let floor = cells.reduce(Float.infinity) { $1[cell] > 0 ? min($0, $1[cell]) : $0 } * 0.9
            func power(_ photo: Int) -> Double { Double(max(cells[photo][cell] - floor, cells[best][cell] * 0.002)) }
            return (log(power(best - 1)) + log(power(best + 1))) / 2 - log(power(best))
        }
        guard bends.count >= 30 else { return check }
        bends.sort()
        let bend = min(bends[bends.count / 2], 0)
        // Half a step away it is a quarter of the way down, and contrast is the root of strength.
        let left = exp(bend / 8), blur = Self.blur(left: left)
        check.between = left
        // Blur grows evenly with the distance from the focus. A little more than just enough.
        if blur > Self.allowed { check.wanted = max(Int((Double(last) * blur / (Self.allowed * 0.85)).rounded(.up)) + 1, last + 2) }
        return check
    }
}
