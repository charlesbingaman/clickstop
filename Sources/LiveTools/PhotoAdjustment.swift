import Foundation
import Words
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How a photo is shown apart from how it was taken: brighter, warmer, or only a part of it. The photo's file never changes.
///
/// A RAW is developed again for this, from the light its sensor saw. Its white balance is a temperature in kelvin and a tint.
///
/// A photo that is only a JPEG has no such light any more, so its colors go warmer or cooler from where they are. The light is worked
/// out backwards from the picture: a camera presses all brightness below white, about as light / (1 + light). Changing the light before
/// that keeps white from being cut off, and leaves what is blown white, because there is nothing in it to bring back.
public struct PhotoAdjustment: Codable, Equatable, Sendable {
    /// In stops.
    public var exposure = 0.0 { didSet { exposure = Self.limited(exposure, Self.exposures) } }
    /// Of a RAW. Nil for the one it was shot with.
    public var balance: WhiteBalance?
    /// Of a JPEG, from blue at -100 to amber at 100.
    public var warmth = 0.0 { didSet { warmth = Self.limited(warmth, Self.colors) } }
    /// Of a JPEG, from green at -100 to magenta at 100.
    public var tint = 0.0 { didSet { tint = Self.limited(tint, Self.colors) } }
    /// What is left of the photo, as parts of it from the top left, and as it is in its file and not as it is turned on screen. Nil for all of it.
    public var crop: PhotoCrop?

    public static let exposures = -5.0...5.0, colors = -100.0...100.0

    public init() {}

    public init(exposure: Double = 0, balance: WhiteBalance? = nil, warmth: Double = 0, tint: Double = 0, crop: PhotoCrop? = nil) {
        self.exposure = Self.limited(exposure, Self.exposures)
        self.balance = balance
        self.warmth = Self.limited(warmth, Self.colors)
        self.tint = Self.limited(tint, Self.colors)
        self.crop = crop
    }

    /// What a later version keeps in addition is left out, and nothing gets out of bounds.
    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init(exposure: try saved.decodeIfPresent(Double.self, forKey: .exposure) ?? 0, balance: try saved.decodeIfPresent(WhiteBalance.self, forKey: .balance),
                  warmth: try saved.decodeIfPresent(Double.self, forKey: .warmth) ?? 0,
                  tint: try saved.decodeIfPresent(Double.self, forKey: .tint) ?? 0, crop: try saved.decodeIfPresent(PhotoCrop.self, forKey: .crop))
    }

    private static func limited(_ value: Double, _ range: ClosedRange<Double>) -> Double { min(max(value, range.lowerBound), range.upperBound) }

    public var isEmpty: Bool { !changesLight && crop == nil }
    public var changesLight: Bool { exposure != 0 || changesColor }
    public var changesColor: Bool { balance != nil || warmth != 0 || tint != 0 }

    /// The same without the crop.
    public var light: PhotoAdjustment { PhotoAdjustment(exposure: exposure, balance: balance, warmth: warmth, tint: tint) }

    /// What another photo can take of it. A RAW has a color temperature, and a JPEG only goes warmer or cooler from where it is.
    public func suited(toRaw isRaw: Bool) -> PhotoAdjustment {
        var look = self
        if isRaw { (look.warmth, look.tint) = (0, 0) } else { look.balance = nil }
        return look
    }

    /// "+0.70 EV, 5,600 K, cropped"
    public var words: String {
        var words: [String] = []
        if exposure != 0 { words.append(Self.stops(exposure) + " EV") }
        if let balance { words.append(WhiteBalance.words(kelvin: balance.kelvin)) }
        if warmth != 0 { words.append(warmth > 0 ? loc("warmer") : loc("cooler")) }
        if tint != 0 { words.append(tint > 0 ? loc("more magenta") : loc("greener")) }
        if crop != nil { words.append(loc("cropped")) }
        return words.joined(separator: ", ")
    }

    /// "+0.70", "−1.00" and "0.00"
    public static func stops(_ value: Double) -> String {
        let parts = Int((value * 100).rounded())
        return "\(parts > 0 ? "+" : parts < 0 ? "\u{2212}" : "")\(abs(parts) / 100).\(abs(parts) / 10 % 10)\(abs(parts) % 10)"
    }

    /// What someone typed: "5600", "5,600 K", "-1.5", "+1 1/3" or "2/3". Nil if it is no number.
    public static func number(_ text: String) -> Double? {
        let text = text.uppercased().replacingOccurrences(of: "\u{2212}", with: "-").replacingOccurrences(of: "EV", with: "").replacingOccurrences(of: "K", with: "")
        let isNegative = text.contains("-"), parts = text.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "+", with: "").split(separator: " ")
        guard (1...2).contains(parts.count) else { return nil }
        var sum = 0.0
        for part in parts {
            let halves = part.split(separator: "/")
            if halves.count == 2, let top = Double(halves[0]), let bottom = Double(halves[1]), bottom > 0 {
                sum += top / bottom
            } else {
                // "5,600" is a thousand, and "1,5" is what much of the world writes for 1.5.
                let digits = part.split(separator: ","), isThousands = digits.count == 2 && digits[1].count == 3
                guard halves.count == 1, let number = Double(digits.joined(separator: isThousands ? "" : ".")) else { return nil }
                sum += number
            }
        }
        return sum.isFinite ? (isNegative ? -sum : sum) : nil
    }

    /// "+12", "−5" and "0"
    public static func points(_ value: Double) -> String {
        let whole = Int(value.rounded())
        return whole < 0 ? "\u{2212}\(-whole)" : whole > 0 ? "+\(whole)" : "0"
    }

    // MARK: Light

    /// How the numbers of a picture stand for light.
    public enum Curve: Sendable, Equatable { case srgb, power(Double) }

    /// Stops of red against blue at the end of the slider, from daylight to about a light bulb, and of green against both.
    private static let warmStops = 1.5, tintStops = 0.8

    /// By how many stops each color changes. Gray stays as bright as it was when only its color changes.
    private func gains(_ light: RawLight?) -> (red: Double, green: Double, blue: Double) {
        if let balance {
            guard let gains = light?.gains(to: balance) else { return (exposure, exposure, exposure) }
            func stops(_ gain: Double) -> Double { exposure + log2(max(gain, 0.01)) }
            return (stops(gains.x), stops(gains.y), stops(gains.z))
        }
        let red = warmth / 100 * Self.warmStops, green = -tint / 100 * Self.tintStops, blue = -red
        let gray = log2(0.2126 * exp2(red) + 0.7152 * exp2(green) + 0.0722 * exp2(blue))
        return (exposure + red - gray, exposure + green - gray, exposure + blue - gray)
    }

    /// What each of the 256 levels becomes, for red, green and blue.
    /// - Parameter light: of a RAW, whose white balance cannot be changed without it.
    public func tables(_ curve: Curve = .srgb, light raw: RawLight? = nil) -> (red: [UInt8], green: [UInt8], blue: [UInt8]) {
        let gains = gains(raw)
        func table(_ stops: Double) -> [UInt8] {
            guard changesLight else { return (0...255).map(UInt8.init) }
            let gain = exp2(stops)
            return (0...255).map { level in
                let shown = Self.light(Double(level) / 255, curve)
                return UInt8((Self.level(gain * shown / (1 + (gain - 1) * shown), curve) * 255).rounded())
            }
        }
        return (table(gains.red), table(gains.green), table(gains.blue))
    }

    private static func light(_ level: Double, _ curve: Curve) -> Double {
        switch curve {
        case .srgb: level <= 0.04045 ? level / 12.92 : pow((level + 0.055) / 1.055, 2.4)
        case .power(let power): pow(level, power)
        }
    }

    private static func level(_ light: Double, _ curve: Curve) -> Double {
        let level = switch curve {
        case .srgb: light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055
        case .power(let power): pow(light, 1 / power)
        }
        return min(max(level, 0), 1)
    }

    /// Makes something gray in the unchanged picture gray. False if it is too bright, too dark or too colorful to go by.
    public mutating func neutralize(_ patch: Patch, _ curve: Curve = .srgb) -> Bool {
        let levels = [patch.red, patch.green, patch.blue]
        guard levels.allSatisfy({ (8...248).contains($0) }) else { return false }
        /// How much light there was, in stops.
        let stops = levels.map { level in
            let shown = Self.light(level / 255, curve)
            return log2(shown / (1 - shown))
        }
        let warmth = (stops[2] - stops[0]) / 2 / Self.warmStops * 100, tint = (stops[1] - (stops[0] + stops[2]) / 2) / Self.tintStops * 100
        guard Self.colors.contains(warmth), Self.colors.contains(tint) else { return false }
        (self.warmth, self.tint) = (warmth.rounded(), tint.rounded())
        return true
    }
}

/// A part of a photo, as fractions of it from its top left.
public struct PhotoCrop: Codable, Equatable, Sendable {
    public private(set) var x: Double, y: Double, width: Double, height: Double

    /// Nil if it is as good as the whole photo.
    public init?(_ area: CGRect) {
        let area = Self.inside(area)
        guard area.width < 0.999 || area.height < 0.999 else { return nil }
        (x, y, width, height) = (area.minX, area.minY, area.width, area.height)
    }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        let area = Self.inside(CGRect(x: try saved.decode(Double.self, forKey: .x), y: try saved.decode(Double.self, forKey: .y),
                                      width: try saved.decode(Double.self, forKey: .width), height: try saved.decode(Double.self, forKey: .height)))
        (x, y, width, height) = (area.minX, area.minY, area.width, area.height)
    }

    private static func inside(_ area: CGRect) -> CGRect {
        let width = min(max(area.width, CropBox.least), 1), height = min(max(area.height, CropBox.least), 1)
        return CGRect(x: min(max(area.minX, 0), 1 - width), y: min(max(area.minY, 0), 1 - height), width: width, height: height)
    }

    public var area: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    /// From a place in the photo to the same place in what is left of it. Beyond 0 and 1 it is cut away.
    public func inner(_ place: CGPoint) -> CGPoint { CGPoint(x: (place.x - x) / width, y: (place.y - y) / height) }

    /// And back.
    public func outer(_ place: CGPoint) -> CGPoint { CGPoint(x: x + place.x * width, y: y + place.y * height) }

    /// Nil if none of it is left.
    public func inner(_ area: CGRect) -> CGRect? {
        let left = area.intersection(self.area)
        guard !left.isNull, left.width > 0, left.height > 0 else { return nil }
        let start = inner(left.origin)
        return CGRect(x: start.x, y: start.y, width: left.width / width, height: left.height / height)
    }

    /// The size of what is left.
    public func size(of photo: CGSize) -> CGSize { CGSize(width: max(1, (photo.width * width).rounded()), height: max(1, (photo.height * height).rounded())) }
}

/// A crop while it is being drawn, in parts of the photo as it is turned on screen.
public struct CropBox: Equatable, Sendable {
    /// Where someone holds it.
    public enum Grip: CaseIterable, Sendable {
        case topLeft, top, topRight, left, inside, right, bottomLeft, bottom, bottomRight

        /// -1 for the left or upper edge, 1 for the right or lower one, 0 for neither.
        var across: Double { switch self { case .topLeft, .left, .bottomLeft: -1; case .topRight, .right, .bottomRight: 1; default: 0 } }
        var down: Double { switch self { case .topLeft, .top, .topRight: -1; case .bottomLeft, .bottom, .bottomRight: 1; default: 0 } }
    }

    public private(set) var area: CGRect
    /// Width by height, both in parts of the photo. Nil for any shape.
    public private(set) var aspect: Double?

    /// A side is never shorter than this.
    public static let least = 0.05

    public init(_ area: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), aspect: Double? = nil) { (self.area, self.aspect) = (area, aspect) }

    public var isWhole: Bool { area.width > 0.999 && area.height > 0.999 }

    /// - Parameter travel: how far the pointer went since it took hold, in parts of the photo.
    public func dragged(_ grip: Grip, by travel: CGSize) -> CropBox {
        var box = self
        guard grip != .inside else {
            box.area.origin = CGPoint(x: Self.limited(area.minX + travel.width, 0, 1 - area.width), y: Self.limited(area.minY + travel.height, 0, 1 - area.height))
            return box
        }
        let (across, down) = (grip.across, grip.down)
        /// The room from the edge that stays to the end of the photo. An edge that is not held stays in the middle when the shape is fixed.
        func room(_ side: Double, _ low: Double, _ high: Double) -> Double { side > 0 ? 1 - low : side < 0 ? high : 2 * min((low + high) / 2, 1 - (low + high) / 2) }
        let wide = room(across, area.minX, area.maxX), high = room(down, area.minY, area.maxY)
        var width = area.width + across * travel.width, height = area.height + down * travel.height
        if let aspect {
            // The direction that goes further counts.
            if across == 0 { width = height * aspect } else if down != 0 { width = max(width, height * aspect) }
            width = Self.limited(width, max(Self.least, Self.least * aspect), min(wide, high * aspect))
            height = width / aspect
        } else {
            width = across == 0 ? area.width : Self.limited(width, Self.least, wide)
            height = down == 0 ? area.height : Self.limited(height, Self.least, high)
        }
        func start(_ side: Double, _ low: Double, _ high: Double, _ length: Double) -> Double { side > 0 ? low : side < 0 ? high - length : (low + high) / 2 - length / 2 }
        box.area = CGRect(x: start(across, area.minX, area.maxX, width), y: start(down, area.minY, area.maxY, height), width: width, height: height)
        return box
    }

    /// In another shape around the same middle, and about as large. Nil lets it have any shape and leaves it as it is.
    public func shaped(_ aspect: Double?) -> CropBox {
        guard let aspect, aspect > 0 else { return CropBox(area) }
        let width = min(max(area.width, area.height * aspect), 1, aspect), height = width / aspect
        return CropBox(CGRect(x: Self.limited(area.midX - width / 2, 0, 1 - width), y: Self.limited(area.midY - height / 2, 0, 1 - height), width: width, height: height), aspect: aspect)
    }

    /// Larger or smaller around its middle, as with a scroll. It moves aside where the photo ends.
    public func scaled(by factor: Double) -> CropBox {
        let most = min(1 / area.width, 1 / area.height), fewest = min(max(Self.least / area.width, Self.least / area.height), 1)
        let factor = Self.limited(factor, fewest, most), width = area.width * factor, height = area.height * factor
        return CropBox(CGRect(x: Self.limited(area.midX - width / 2, 0, 1 - width), y: Self.limited(area.midY - height / 2, 0, 1 - height), width: width, height: height), aspect: aspect)
    }

    private static func limited(_ value: Double, _ low: Double, _ high: Double) -> Double { min(max(value, low), max(low, high)) }

    /// What a pointer holds at this place. Nil outside.
    /// - Parameters:
    ///   - frame: where the whole photo lies.
    ///   - reach: how near an edge has to be, in points. A finger needs more than a mouse.
    public func grip(at place: CGPoint, in frame: CGRect, reach: Double = 22) -> Grip? {
        let box = CGRect(x: frame.minX + area.minX * frame.width, y: frame.minY + area.minY * frame.height, width: area.width * frame.width, height: area.height * frame.height)
        guard box.insetBy(dx: -reach, dy: -reach).contains(place) else { return nil }
        /// In a small box the middle third is still for moving it.
        func side(_ value: Double, _ low: Double, _ high: Double) -> Int {
            let reach = min(reach, (high - low) / 3)
            return value < low + reach ? 0 : value > high - reach ? 2 : 1
        }
        return Grip.allCases[side(place.y, box.minY, box.maxY) * 3 + side(place.x, box.minX, box.maxX)]
    }
}
