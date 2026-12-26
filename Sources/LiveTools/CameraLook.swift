import Foundation

/// How a camera finishes a photo, learned from the photo itself: its RAW gives the light, and the JPEG inside shows what the camera made of it.
/// With this, a RAW that is developed again has the look it had before, and only what someone changes is different.
///
/// It has three parts: a curve from light to brightness, a cube that corrects each color, and a coarse map of where the camera
/// brightened or darkened parts of the photo.
public struct CameraLook: Sendable {
    /// Points along each side of the cube, and of the curve.
    public static let side = 17, steps = 1024
    /// White is 1. More than this much light is white in any case.
    static let most: Float = 8, bend: Float = 64

    /// From the encoded light to a level from 0 to 1.
    public let curve: [Float]
    /// What is added for each color: four numbers, of which the last is not used. Red goes up first, then green, then blue.
    public let cube: [Float]
    /// In stops, row by row from the top left.
    public let map: [Float]
    public let mapWidth: Int, mapHeight: Int

    /// Light on a scale where equal steps look about equal.
    static func encoded(_ light: Float) -> Float { log2(1 + min(max(light, 0), most) * bend) / log2(1 + most * bend) }
    private static func decoded(_ place: Float) -> Float { (exp2(place * log2(1 + most * bend)) - 1) / bend }

    /// - Parameters:
    ///   - light: the RAW as shot, in light and the wide colors of BT.2020. White is 1.
    ///   - shown: the camera's own picture at the same places, in levels from 0 to 1.
    public init?(light: [SIMD3<Float>], shown: [SIMD3<Float>], width: Int, height: Int) {
        guard width >= 16, height >= 16, light.count == width * height, shown.count == light.count else { return nil }
        (mapWidth, mapHeight) = width >= height ? (24, max(8, 24 * height / width)) : (max(8, 24 * width / height), 24)
        var map = [Float](repeating: 0, count: mapWidth * mapHeight)
        // The map needs the curve and colors, and they get better with the map.
        var fit = Fit(light, shown)
        for _ in 0..<2 {
            let more = Self.map(fit, light, shown, map, width, height, mapWidth, mapHeight)
            for index in map.indices { map[index] = min(max(map[index] + more[index], -1), 1) }
            fit = Fit(Self.lit(light, map, width, height, mapWidth, mapHeight), shown)
        }
        (curve, cube, self.map) = (fit.curve, fit.cube, map)
    }

    /// The finished color at a place, from 0 to 1 across and down.
    public func shown(_ light: SIMD3<Float>, x: Float, y: Float) -> SIMD3<Float> {
        Self.finish(light * exp2(Self.stops(map, mapWidth, mapHeight, x, y)), curve, cube)
    }

    fileprivate static func finish(_ light: SIMD3<Float>, _ curve: [Float], _ cube: [Float]) -> SIMD3<Float> {
        let place = SIMD3(encoded(light.x), encoded(light.y), encoded(light.z))
        var color = SIMD3<Float>()
        for index in 0..<3 {
            let at = place[index] * Float(steps), low = min(Int(at), steps - 1)
            color[index] = curve[low] + (curve[low + 1] - curve[low]) * (at - Float(low))
        }
        for (node, weight) in corners(place) { color += weight * SIMD3(cube[node * 4], cube[node * 4 + 1], cube[node * 4 + 2]) }
        return color.clamped(lowerBound: .zero, upperBound: .one)
    }

    /// The eight points of the cube around a color, and how much each counts.
    fileprivate static func corners(_ place: SIMD3<Float>) -> [(Int, Float)] {
        let at = place * Float(side - 1)
        let low = SIMD3<Int>(min(Int(at.x), side - 2), min(Int(at.y), side - 2), min(Int(at.z), side - 2))
        let part = at - SIMD3(Float(low.x), Float(low.y), Float(low.z)), rest = SIMD3<Float>.one - part
        let first = low.x + side * (low.y + side * low.z)
        return [
            (first, rest.x * rest.y * rest.z), (first + 1, part.x * rest.y * rest.z),
            (first + side, rest.x * part.y * rest.z), (first + side + 1, part.x * part.y * rest.z),
            (first + side * side, rest.x * rest.y * part.z), (first + side * side + 1, part.x * rest.y * part.z),
            (first + side * side + side, rest.x * part.y * part.z), (first + side * side + side + 1, part.x * part.y * part.z),
        ]
    }

    // MARK: The map

    private static func stops(_ map: [Float], _ width: Int, _ height: Int, _ x: Float, _ y: Float) -> Float {
        let across = min(max(x * Float(width) - 0.5, 0), Float(width - 1)), down = min(max(y * Float(height) - 0.5, 0), Float(height - 1))
        let left = min(Int(across), width - 2), top = min(Int(down), height - 2), right = across - Float(left), bottom = down - Float(top)
        let row = top * width + left
        return (map[row] * (1 - right) + map[row + 1] * right) * (1 - bottom) + (map[row + width] * (1 - right) + map[row + width + 1] * right) * bottom
    }

    private static func lit(_ light: [SIMD3<Float>], _ map: [Float], _ width: Int, _ height: Int, _ across: Int, _ down: Int) -> [SIMD3<Float>] {
        light.indices.map { index in
            light[index] * exp2(stops(map, across, down, (Float(index % width) + 0.5) / Float(width), (Float(index / width) + 0.5) / Float(height)))
        }
    }

    /// How many stops each part of the photo is away from what the curve and the cube say.
    private static func map(_ fit: Fit, _ light: [SIMD3<Float>], _ shown: [SIMD3<Float>], _ old: [Float], _ width: Int, _ height: Int, _ across: Int, _ down: Int) -> [Float] {
        let light = lit(light, old, width, height, across, down)
        var (missing, steepness) = ([Float](repeating: 0, count: across * down), [Float](repeating: 0, count: across * down))
        for index in light.indices {
            let wanted = shown[index]
            // What is black or blown says nothing about light.
            guard wanted.min() > 0.01, wanted.max() < 0.985 else { continue }
            let made = finish(light[index], fit.curve, fit.cube), brighter = finish(light[index] * exp2(0.25), fit.curve, fit.cube)
            let slope = max((brighter - made).sum() / 3 * 4, 0), cell = index / width * down / height * across + index % width * across / width
            missing[cell] += slope * (wanted - made).sum() / 3
            steepness[cell] += slope * slope
        }
        // Soft enough that no edge can be seen.
        for _ in 0..<2 {
            missing = softened(missing, across, down)
            steepness = softened(steepness, across, down)
        }
        let least = 0.02 * Float(width * height) / Float(across * down)
        return zip(missing, steepness).map { min(max($0 / ($1 + least), -0.5), 0.5) }
    }

    private static func softened(_ values: [Float], _ width: Int, _ height: Int) -> [Float] {
        func blur(_ values: [Float], _ step: Int, _ place: (Int) -> Int, _ count: Int) -> [Float] {
            values.indices.map { index in
                let at = place(index)
                return (values[index] * 2 + values[at > 0 ? index - step : index] + values[at < count - 1 ? index + step : index]) / 4
            }
        }
        return blur(blur(values, 1, { $0 % width }, width), width, { $0 / width }, height)
    }

    // MARK: The curve and the cube

    private struct Fit {
        let curve: [Float]
        let cube: [Float]

        init(_ light: [SIMD3<Float>], _ shown: [SIMD3<Float>]) {
            curve = CameraLook.curve(light, shown)
            cube = CameraLook.cube(light, shown, curve)
        }
    }

    /// Brightness as Canon's standard style makes it of light. It continues the curve where a photo has nothing as bright or as dark.
    private static let usual: [(light: Float, level: Float)] = [
        (0, 0), (0.002, 0.03), (0.005, 0.058), (0.01, 0.1), (0.02, 0.18), (0.05, 0.341), (0.1, 0.518), (0.18, 0.696), (0.3, 0.802), (0.5, 0.914),
        (0.7, 0.973), (1, 0.99), (1.5, 0.997), (2, 1), (8, 1),
    ]

    private static func usual(_ light: Float) -> Float {
        guard let next = usual.firstIndex(where: { $0.light > light }), next > 0 else { return 1 }
        let (a, b) = (usual[next - 1], usual[next])
        return a.level + (b.level - a.level) * (light - a.light) / (b.light - a.light)
    }

    /// The light that usually has this level.
    private static func usualLight(_ level: Float) -> Float {
        guard level > 0, let next = usual.firstIndex(where: { $0.level >= level }), next > 0 else { return 0 }
        let (a, b) = (usual[next - 1], usual[next])
        return a.light + (b.light - a.light) * (level - a.level) / (b.level - a.level)
    }

    private static func curve(_ light: [SIMD3<Float>], _ shown: [SIMD3<Float>]) -> [Float] {
        let gray = SIMD3<Float>(0.2627, 0.678, 0.0593), bins = 64
        var levels = [[Float]](repeating: [], count: bins)
        for (light, shown) in zip(light, shown) {
            levels[min(Int(encoded((light * gray).sum()) * Float(bins)), bins - 1)].append((shown * gray).sum())
        }
        var points: [(place: Float, level: Float)] = []
        for (bin, levels) in levels.enumerated() where levels.count > max(6, light.count / 3000) {
            let level = levels.sorted()[levels.count / 2]
            points.append(((Float(bin) + 0.5) / Float(bins), max(level, points.last?.level ?? 0)))
        }
        guard let first = points.first, let last = points.last else { return (0...steps).map { usual(decoded(Float($0) / Float(steps))) } }
        let below = usualLight(first.level) / max(decoded(first.place), 1e-5), above = usualLight(min(last.level, 0.999)) / max(decoded(last.place), 1e-5)
        var next = 0
        return (0...steps).map { step in
            let place = Float(step) / Float(steps)
            if place <= first.place { return min(usual(decoded(place) * below), first.level) }
            if place >= last.place { return max(usual(decoded(place) * above), last.level) }
            while points[next].place < place { next += 1 }
            let (a, b) = (points[next - 1], points[next])
            return a.level + (b.level - a.level) * (place - a.place) / (b.place - a.place)
        }
    }

    /// The smoothest cube that turns what the curve makes into what the camera showed. Where the photo has no such color, it goes back to nothing.
    private static func cube(_ light: [SIMD3<Float>], _ shown: [SIMD3<Float>], _ curve: [Float]) -> [Float] {
        let side = side, count = side * side * side, smooth: Float = 0.3, small: Float = 0.02
        let none = [Float](repeating: 0, count: count * 4), scale = Float(count) / Float(light.count)
        // The normal equations. A point only meets the 27 around it.
        var links = [Float](repeating: 0, count: count * 27), wanted = [SIMD3<Float>](repeating: .zero, count: count)
        for (light, shown) in zip(light, shown) {
            let corners = corners(SIMD3(encoded(light.x), encoded(light.y), encoded(light.z)))
            let isInside = shown.min() > 0.004 && shown.max() < 0.996, weight = (isInside ? 1.05 : 0.05) * scale
            let missing = shown - finish(light, curve, none)
            for (index, (node, part)) in corners.enumerated() {
                wanted[node] += weight * part * missing
                for (other, (_, otherPart)) in corners.enumerated() {
                    let step = ((other & 1) - (index & 1)) + 3 * ((other >> 1 & 1) - (index >> 1 & 1)) + 9 * ((other >> 2) - (index >> 2))
                    links[node * 27 + 13 + step] += weight * part * otherPart
                }
            }
        }
        let strides = [1, side, side * side]
        let reaches = (0..<27).map { ($0 % 3 - 1) + side * ($0 / 3 % 3 - 1) + side * side * ($0 / 9 - 1) }
        func apply(_ x: [SIMD3<Float>]) -> [SIMD3<Float>] {
            var result = x.map { $0 * small }
            x.withUnsafeBufferPointer { x in
                result.withUnsafeMutableBufferPointer { result in
                    links.withUnsafeBufferPointer { links in
                        for node in 0..<count {
                            var sum = SIMD3<Float>.zero
                            for link in 0..<27 where links[node * 27 + link] != 0 { sum += links[node * 27 + link] * x[node + reaches[link]] }
                            result[node] += sum
                        }
                    }
                    for (axis, stride) in strides.enumerated() {
                        for node in 0..<count {
                            let place = node / strides[axis] % side
                            guard place > 0, place < side - 1 else { continue }
                            let bend = smooth * (x[node - stride] - 2 * x[node] + x[node + stride])
                            result[node - stride] += bend
                            result[node] -= 2 * bend
                            result[node + stride] += bend
                        }
                    }
                }
            }
            return result
        }
        // Conjugate gradients, for the three colors at once.
        var x = [SIMD3<Float>](repeating: .zero, count: count), rest = wanted, way = rest
        func dot(_ a: [SIMD3<Float>], _ b: [SIMD3<Float>]) -> SIMD3<Float> { zip(a, b).reduce(into: .zero) { $0 += $1.0 * $1.1 } }
        var size = dot(rest, rest)
        let enough = size * 1e-6 + SIMD3(repeating: 1e-12)
        for _ in 0..<120 {
            let moved = apply(way), along = dot(way, moved)
            let step = SIMD3<Float>(along.x > 0 ? size.x / along.x : 0, along.y > 0 ? size.y / along.y : 0, along.z > 0 ? size.z / along.z : 0)
            for node in 0..<count {
                x[node] += step * way[node]
                rest[node] -= step * moved[node]
            }
            let new = dot(rest, rest)
            if new.x <= enough.x, new.y <= enough.y, new.z <= enough.z { break }
            let turn = SIMD3<Float>(size.x > 0 ? new.x / size.x : 0, size.y > 0 ? new.y / size.y : 0, size.z > 0 ? new.z / size.z : 0)
            for node in 0..<count { way[node] = rest[node] + turn * way[node] }
            size = new
        }
        return x.flatMap { [$0.x, $0.y, $0.z, 0] }
    }
}
