import Cameras
import Foundation

/// The color of the light that a photo is balanced for, on the same scale as in Lightroom and Camera Raw.
public struct WhiteBalance: Codable, Equatable, Sendable {
    public private(set) var kelvin: Double
    /// From green at -150 to magenta at 150.
    public private(set) var tint: Double

    public static let temperatures = 2000.0...50_000.0, tints = -150.0...150.0

    public init(kelvin: Double, tint: Double) {
        self.kelvin = min(max(kelvin.isFinite ? kelvin : 5500, Self.temperatures.lowerBound), Self.temperatures.upperBound)
        self.tint = min(max(tint.isFinite ? tint : 0, Self.tints.lowerBound), Self.tints.upperBound)
    }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kelvin: try saved.decode(Double.self, forKey: .kelvin), tint: try saved.decode(Double.self, forKey: .tint))
    }

    /// Changes in even steps of this look even, which steps in kelvin do not.
    public var mired: Double { 1e6 / kelvin }

    /// "5,600 K"
    public static func words(kelvin: Double) -> String {
        let whole = Int(kelvin.rounded())
        return "\(whole / 1000),\(String(1000 + whole % 1000).dropFirst()) K"
    }

    // MARK: Chromaticity

    /// Robertson's lines of equal temperature (1968): reciprocal megakelvin, the place on the black body curve in CIE 1960 u and v, and the slope.
    private static let lines: [(mired: Double, u: Double, v: Double, slope: Double)] = [
        (0, 0.18006, 0.26352, -0.24341), (10, 0.18066, 0.26589, -0.25479), (20, 0.18133, 0.26846, -0.26876), (30, 0.18208, 0.27119, -0.28539),
        (40, 0.18293, 0.27407, -0.30470), (50, 0.18388, 0.27709, -0.32675), (60, 0.18494, 0.28021, -0.35156), (70, 0.18611, 0.28342, -0.37915),
        (80, 0.18740, 0.28668, -0.40955), (90, 0.18880, 0.28997, -0.44278), (100, 0.19032, 0.29326, -0.47888), (125, 0.19462, 0.30141, -0.58204),
        (150, 0.19962, 0.30921, -0.70471), (175, 0.20525, 0.31647, -0.84901), (200, 0.21142, 0.32312, -1.0182), (225, 0.21807, 0.32909, -1.2168),
        (250, 0.22511, 0.33439, -1.4512), (275, 0.23247, 0.33904, -1.7298), (300, 0.24010, 0.34308, -2.0637), (325, 0.24702, 0.34655, -2.4681),
        (350, 0.25591, 0.34951, -2.9641), (375, 0.26400, 0.35200, -3.5814), (400, 0.27218, 0.35407, -4.3633), (425, 0.28039, 0.35577, -5.3762),
        (450, 0.28863, 0.35714, -6.7262), (475, 0.29685, 0.35823, -8.5955), (500, 0.30505, 0.35907, -11.324), (525, 0.31320, 0.35968, -15.628),
        (550, 0.32129, 0.36011, -23.325), (575, 0.32931, 0.36038, -40.770), (600, 0.33724, 0.36051, -116.45),
    ]

    /// How far one point of tint is from the curve, in 1960 u and v. Magenta lies below it.
    private static let tintScale = -3000.0

    /// Along a line of equal temperature, one long.
    private static func direction(_ slope: Double) -> SIMD2<Double> {
        let length = (1 + slope * slope).squareRoot()
        return SIMD2(1 / length, slope / length)
    }

    init(_ place: Chromaticity) {
        let u = 2 * place.x / (1.5 - place.x + 6 * place.y), v = 3 * place.y / (1.5 - place.x + 6 * place.y)
        func distance(_ index: Int) -> Double {
            let line = Self.lines[index], way = Self.direction(line.slope)
            return (v - line.v) * way.x - (u - line.u) * way.y
        }
        // The first line that the place lies beyond.
        let next = (1..<Self.lines.count).first { distance($0) <= 0 } ?? Self.lines.count - 1
        let before = Self.lines[next - 1], after = Self.lines[next]
        let left = max(distance(next - 1), 0), right = max(-distance(next), 0)
        let part = left + right > 0 ? left / (left + right) : 0
        let way = Self.direction(before.slope) * (1 - part) + Self.direction(after.slope) * part, length = (way * way).sum().squareRoot()
        let off = SIMD2(u - (before.u * (1 - part) + after.u * part), v - (before.v * (1 - part) + after.v * part))
        let mired = before.mired * (1 - part) + after.mired * part
        self.init(kelvin: mired > 0 ? 1e6 / mired : 50_000, tint: (off * way).sum() / length * Self.tintScale)
    }

    var chromaticity: Chromaticity {
        let index = (0..<Self.lines.count - 2).first { mired < Self.lines[$0 + 1].mired } ?? Self.lines.count - 2
        let before = Self.lines[index], after = Self.lines[index + 1], part = (mired - before.mired) / (after.mired - before.mired)
        let way = Self.direction(before.slope) * (1 - part) + Self.direction(after.slope) * part, length = (way * way).sum().squareRoot()
        let u = before.u * (1 - part) + after.u * part + way.x / length * tint / Self.tintScale
        let v = before.v * (1 - part) + after.v * part + way.y / length * tint / Self.tintScale
        return Chromaticity(x: 1.5 * u / (u - 4 * v + 2), y: v / (u - 4 * v + 2))
    }
}

/// CIE 1931 x and y.
public struct Chromaticity: Equatable, Sendable {
    public var x: Double, y: Double

    public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }

    static let daylight = Chromaticity(x: 0.3127, y: 0.3290)
    /// With a brightness of one.
    var color: SIMD3<Double> { SIMD3(x / y, 1, (1 - x - y) / y) }
}

/// Three rows of three.
public struct ColorMatrix: Equatable, Sendable {
    public var rows: [SIMD3<Double>]

    init(_ values: [Double]) { rows = (0..<3).map { SIMD3(values[$0 * 3], values[$0 * 3 + 1], values[$0 * 3 + 2]) } }
    private init(rows: [SIMD3<Double>]) { self.rows = rows }
    init(diagonal: SIMD3<Double>) { self.init([diagonal.x, 0, 0, 0, diagonal.y, 0, 0, 0, diagonal.z]) }

    public static func * (a: ColorMatrix, b: SIMD3<Double>) -> SIMD3<Double> { SIMD3((a.rows[0] * b).sum(), (a.rows[1] * b).sum(), (a.rows[2] * b).sum()) }
    static func * (a: ColorMatrix, b: ColorMatrix) -> ColorMatrix { ColorMatrix(rows: a.rows.map { $0.x * b.rows[0] + $0.y * b.rows[1] + $0.z * b.rows[2] }) }
    static func * (a: Double, b: ColorMatrix) -> ColorMatrix { ColorMatrix(rows: b.rows.map { a * $0 }) }
    static func + (a: ColorMatrix, b: ColorMatrix) -> ColorMatrix { ColorMatrix(rows: zip(a.rows, b.rows).map { $0 + $1 }) }

    var inverse: ColorMatrix {
        func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> { SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
        let columns = [cross(rows[1], rows[2]), cross(rows[2], rows[0]), cross(rows[0], rows[1])], size = (rows[0] * columns[0]).sum()
        return ColorMatrix(rows: (0..<3).map { SIMD3(columns[0][$0], columns[1][$0], columns[2][$0]) / size })
    }

    static let toSRGB = ColorMatrix([3.2404542, -1.5371385, -0.4985314, -0.9692660, 1.8760108, 0.0415560, 0.0556434, -0.2040259, 1.0572252])
    /// The wide colors of ITU-R BT.2020, in which hardly any color of a photo is negative.
    static let toWide = ColorMatrix([1.7166512, -0.3556708, -0.2533663, -0.6666844, 1.6164812, 0.0157685, 0.0176399, -0.0427706, 0.9421031])

    /// Shows a white of one light as white of another (Bradford).
    static func adapting(_ from: Chromaticity, to: Chromaticity) -> ColorMatrix {
        let cones = ColorMatrix([0.8951, 0.2664, -0.1614, -0.7502, 1.7135, 0.0367, 0.0389, -0.0685, 1.0296])
        return cones.inverse * ColorMatrix(diagonal: (cones * to.color) / (cones * from.color)) * cones
    }
}

/// How the sensor of a camera sees colors: what turns CIE XYZ into its red, green and blue, for the light of a bulb and for daylight.
struct SensorColors: Sendable {
    let bulb: ColorMatrix, day: ColorMatrix

    /// In between, they are mixed by reciprocal temperature.
    func matrix(at kelvin: Double) -> ColorMatrix {
        let part = min(max((1 / kelvin - 1 / 6500) / (1 / 2850 - 1 / 6500), 0), 1)
        return part * bulb + (1 - part) * day
    }

    /// Measured values that Adobe publishes for each camera, in parts of 10,000. Without the ones for a bulb, daylight has to do.
    private static let known: [String: (day: [Double], bulb: [Double]?)] = [
        "R5": ([9766, -2953, -1254, -4276, 12116, 2433, -437, 1336, 5131], [11600, -6048, 405, -3331, 10643, 3113, -7, 513, 6109]),
        "5DS": ([6250, -711, -808, -5153, 12794, 2636, -1249, 2198, 5610], [6848, -1661, -221, -3904, 10931, 3434, -470, 1251, 6039]),
        "ILCE-5100": ([5991, -1456, -455, -4764, 12135, 2980, -707, 1425, 6701], [6123, -1803, -213, -4145, 11075, 3541, -410, 927, 7033]),
        "R": ([8293, -1789, -1094, -5025, 12925, 2327, -1199, 2769, 6108], nil),
        "RP": ([8608, -2097, -1178, -5425, 13265, 2383, -1149, 2238, 5680], nil),
        "R3": ([9423, -2839, -1195, -4532, 12377, 2415, -483, 1374, 5276], nil),
        "R6": ([8293, -1611, -1132, -4759, 12711, 2275, -1013, 2415, 5509], nil),
        "R6 Mark II": ([9539, -2795, -1224, -4175, 11998, 2458, -465, 1755, 6048], nil),
        "R6 Mark III": ([8309, -1786, -1095, -4851, 12736, 2353, -956, 1911, 5534], nil),
        "R5 Mark II": ([9396, -2598, -1207, -4408, 12296, 2369, -505, 1575, 6077], nil),
        "R7": ([10424, -3138, -1300, -4221, 11938, 2584, -547, 1658, 6183], nil),
        "R8": ([9539, -2795, -1224, -4175, 11998, 2458, -465, 1755, 6048], nil),
        "R10": ([9269, -2012, -1107, -3990, 11762, 2527, -569, 2093, 4913], nil),
        "R50": ([9269, -2012, -1107, -3990, 11762, 2527, -569, 2093, 4913], nil),
        "R100": ([8230, -1515, -1032, -4179, 12005, 2454, -649, 2076, 4711], nil),
        "R1": ([9020, -2275, -1209, -4916, 12856, 2284, -923, 1953, 5928], nil),
        "5D Mark IV": ([6446, -366, -864, -4436, 12204, 2513, -952, 2496, 6348], nil),
        "5D Mark III": ([6722, -635, -963, -4287, 12460, 2028, -908, 2162, 5668], nil),
        "6D Mark II": ([6875, -970, -932, -4691, 12459, 2501, -874, 1953, 5809], nil),
        "6D": ([7034, -804, -1014, -4420, 12564, 2058, -851, 1994, 5758], nil),
        "EOS-1D X Mark III": ([8971, -2022, -1242, -5405, 13249, 2380, -1280, 2483, 6072], nil),
        "EOS-1D X Mark II": ([7596, -978, -967, -4808, 12571, 2503, -1398, 2567, 5752], nil),
        "90D": ([11498, -3759, -1516, -5073, 12954, 2349, -892, 1867, 6118], nil),
        "80D": ([7457, -671, -937, -4849, 12495, 2643, -1213, 2354, 5492], nil),
        "7D Mark II": ([7268, -1082, -969, -4186, 11839, 2663, -825, 2029, 5839], nil),
        "M50": ([8532, -701, -1167, -4095, 11879, 2508, -797, 2424, 7010], nil),
        "M6 Mark II": ([11498, -3759, -1516, -5073, 12954, 2349, -892, 1867, 6118], nil),
        "R50 V": ([9089, -1810, -1209, -4294, 12116, 2454, -498, 1862, 4923], nil),
        "EOS-1D X": ([6847, -614, -1014, -4669, 12737, 2139, -1197, 2488, 6846], nil),
        "EOS-1D Mark IV": ([6014, -220, -795, -4109, 12014, 2361, -561, 1824, 5787], nil),
        "5D Mark II": ([4716, 603, -830, -7798, 15474, 2480, -1496, 1937, 6651], nil),
        "7D": ([6844, -996, -856, -3876, 11761, 2396, -593, 1772, 6198], nil),
        "70D": ([7034, -804, -1014, -4420, 12564, 2058, -851, 1994, 5758], nil),
        "60D": ([6719, -994, -925, -4408, 12426, 2211, -887, 2129, 6051], nil),
        "50D": ([4920, 616, -593, -6493, 13964, 2784, -1774, 3178, 7005], nil),
        "77D": ([7377, -742, -998, -4235, 11981, 2549, -673, 1918, 5538], nil),
        "850D": ([9079, -1923, -1236, -4677, 12454, 2492, -922, 2319, 5565], nil),
        "800D": ([6970, -512, -968, -4425, 12161, 2553, -739, 1982, 5601], nil),
        "760D": ([6362, -823, -847, -4426, 12109, 2616, -743, 1857, 5635], nil),
        "750D": ([6362, -823, -847, -4426, 12109, 2616, -743, 1857, 5635], nil),
        "700D": ([6602, -841, -939, -4472, 12458, 2247, -975, 2039, 6148], nil),
        "650D": ([6602, -841, -939, -4472, 12458, 2247, -975, 2039, 6148], nil),
        "600D": ([6461, -907, -882, -4300, 12184, 2378, -819, 1944, 5931], nil),
        "550D": ([6941, -1164, -857, -3825, 11597, 2534, -416, 1540, 6039], nil),
        "500D": ([4763, 712, -646, -6821, 14399, 2640, -1921, 3276, 6561], nil),
        "250D": ([9079, -1923, -1236, -4677, 12454, 2492, -922, 2319, 5565], nil),
        "200D": ([7377, -742, -998, -4235, 11981, 2549, -673, 1918, 5538], nil),
        "100D": ([6602, -841, -939, -4472, 12458, 2247, -975, 2039, 6148], nil),
        "2000D": ([8300, -2110, -1120, -4917, 12694, 2482, -938, 2141, 5666], nil),
        "1300D": ([6939, -1016, -866, -4428, 12473, 2177, -1175, 2178, 6162], nil),
        "1200D": ([6461, -907, -882, -4300, 12184, 2378, -819, 1944, 5931], nil),
        "1100D": ([6444, -904, -893, -4563, 12308, 2535, -903, 2016, 6728], nil),
        "4000D": ([6939, -1016, -866, -4428, 12473, 2177, -1175, 2178, 6162], nil),
        "M50 Mark II": ([10463, -2173, -1437, -4856, 12635, 2482, -1216, 2915, 7237], nil),
        "M200": ([10463, -2173, -1437, -4856, 12635, 2482, -1216, 2915, 7237], nil),
        "M100": ([8532, -701, -1167, -4095, 11879, 2508, -797, 2424, 7010], nil),
        "M10": ([6400, -480, -888, -5294, 13416, 2047, -1296, 2203, 6137], nil),
        "M6": ([8532, -701, -1167, -4095, 11879, 2508, -797, 2424, 7010], nil),
        "M5": ([8532, -701, -1167, -4095, 11879, 2508, -797, 2424, 7010], nil),
        "M3": ([6362, -823, -847, -4426, 12109, 2616, -743, 1857, 5635], nil),
        "M2": ([6400, -480, -888, -5294, 13416, 2047, -1296, 2203, 6137], nil),
        "40D": ([6071, -747, -856, -7653, 15365, 2441, -2025, 2553, 7315], nil),
        "450D": ([5784, -262, -821, -7539, 15064, 2672, -1982, 2681, 7427], nil),
        "1000D": ([6771, -1139, -977, -7818, 15123, 2928, -1244, 1437, 7533], nil),
        "M": ([6602, -841, -939, -4472, 12458, 2247, -975, 2039, 6148], nil),
        "ILCE-7RM2": ([6629, -1900, -483, -4618, 12349, 2550, -622, 1381, 6514], nil),
        "ILX-LR1": ([8200, -2976, -719, -4296, 12053, 2532, -429, 1282, 5774], nil),
    ]

    private static let sameAs = ["R5 C": "R5", "R5C": "R5", "5DS R": "5DS"]

    /// Of the R5 for a camera that is not in the list. Its temperatures are then near those in Lightroom, and not the same.
    init(camera: String?) {
        // Photos name their camera as it does itself: "Canon EOS R6m2", or "Canon EOS REBEL T7i".
        let known = camera.map { CameraModel.canon($0)?.name ?? $0 } ?? ""
        let name = ["Canon EOS ", "EOS ", "Canon "].first { known.hasPrefix($0) }.map { String(known.dropFirst($0.count)) } ?? known
        let values = Self.known[Self.sameAs[name] ?? name] ?? Self.known["R5"]!
        day = 0.0001 * ColorMatrix(values.day)
        bulb = values.bulb.map { 0.0001 * ColorMatrix($0) } ?? day
    }
}

/// The light a RAW was taken in, as its camera saw it, and what another white balance makes of its colors.
public struct RawLight: Equatable, Sendable {
    /// What the camera chose or was set to, as Lightroom shows it for "As Shot".
    public let asShot: WhiteBalance
    private let camera: String?
    private var sensor: SensorColors { SensorColors(camera: camera) }

    public static func == (a: RawLight, b: RawLight) -> Bool { a.asShot == b.asShot && a.camera == b.camera }

    /// - Parameter neutral: red, green and blue that the sensor gives for gray, in any scale.
    public init?(camera: String?, neutral: SIMD3<Double>) {
        guard (0..<3).allSatisfy({ neutral[$0] > 0 && neutral[$0].isFinite }), let place = Self.light(neutral, SensorColors(camera: camera)) else { return nil }
        self.init(camera: camera, chromaticity: place)
    }

    public init(camera: String?, chromaticity: Chromaticity) {
        let exact = WhiteBalance(chromaticity)
        self.camera = camera
        // As Lightroom rounds it, so that both show the same.
        asShot = WhiteBalance(kelvin: Self.rounded(exact.kelvin), tint: exact.tint.rounded())
    }

    /// To 50 K, as the numbers on a slider.
    public static func rounded(_ kelvin: Double) -> Double { (kelvin / 50).rounded() * 50 }

    /// The matrix depends on the light, and the light on the matrix.
    private static func light(_ neutral: SIMD3<Double>, _ sensor: SensorColors) -> Chromaticity? {
        var place = Chromaticity(x: 0.3457, y: 0.3585)
        for _ in 0..<30 {
            let color = sensor.matrix(at: WhiteBalance(place).kelvin).inverse * neutral, sum = color.sum()
            guard sum > 0, color.y > 0 else { return nil }
            let next = Chromaticity(x: color.x / sum, y: color.y / sum), change = abs(next.x - place.x) + abs(next.y - place.y)
            guard (0.05...0.75).contains(next.x), (0.05...0.75).contains(next.y) else { return nil }
            place = next
            if change < 1e-7 { break }
        }
        return place
    }

    /// From the sensor's colors to finished ones, both as light and not as levels, when the photo is balanced for this light. Gray stays as bright as its green.
    private func finishing(_ balance: WhiteBalance, _ colors: ColorMatrix) -> ColorMatrix {
        let place = balance.chromaticity, matrix = sensor.matrix(at: balance.kelvin), white = matrix * place.color
        return white.y * (colors * .adapting(place, to: .daylight) * matrix.inverse)
    }

    /// Turns colors that are finished for the light as shot into those for another one. In light and not levels, and the wide colors of BT.2020.
    public func change(to balance: WhiteBalance) -> ColorMatrix { finishing(balance, .toWide) * finishing(asShot, .toWide).inverse }

    /// What it does to a gray, for red, green and blue of sRGB. Good enough for a small picture.
    func gains(to balance: WhiteBalance) -> SIMD3<Double> {
        let change: ColorMatrix = finishing(balance, .toSRGB) * finishing(asShot, .toSRGB).inverse
        return change * SIMD3(1, 1, 1)
    }

    /// The white balance that makes something gray.
    /// - Parameter color: as it is finished for the light as shot, in light and the wide colors of BT.2020.
    public func balance(makingGray color: SIMD3<Double>) -> WhiteBalance? {
        let seen = finishing(asShot, .toWide).inverse * color
        guard (0..<3).allSatisfy({ seen[$0] > 0 }), let place = Self.light(seen, sensor) else { return nil }
        let found = WhiteBalance(place)
        guard abs(found.tint) < WhiteBalance.tints.upperBound, found.kelvin > WhiteBalance.temperatures.lowerBound else { return nil }
        return WhiteBalance(kelvin: Self.rounded(found.kelvin), tint: found.tint.rounded())
    }
}
