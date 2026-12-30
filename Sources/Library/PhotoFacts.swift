import Foundation
import Words

/// What the camera wrote about a photo.
public struct PhotoFacts: Codable, Equatable, Sendable {
    /// By the camera's own clock, read as if it were UTC. Show it in UTC too, so that no time zone shifts it.
    public var taken: Date?
    public var camera: String?
    public var lens: String?
    public var iso: Int?
    /// Seconds.
    public var shutter: Double?
    public var aperture: Double?
    /// Millimeters.
    public var focalLength: Double?
    public var exposureBias: Double?
    /// As it is shown, so already turned upright.
    public var width: Int?
    public var height: Int?
    /// 1 to 8, as in Exif. 1 is upright.
    public var orientation = 1
    /// The pictures inside a RAW do not say which colors they use, so the notes have to.
    public var isAdobeRGB = false
    /// The areas that were in focus, as parts of the upright picture, from the top left.
    public var focusAreas: [Area] = []

    /// A rectangle in parts of the picture, from 0 to 1.
    public struct Area: Codable, Equatable, Sendable {
        public var x, y, width, height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            (self.x, self.y, self.width, self.height) = (x, y, width, height)
        }

        public var centerX: Double { x + width / 2 }
        public var centerY: Double { y + height / 2 }

        /// Turns an area of the picture as the sensor saw it into one of the upright picture.
        func turned(_ orientation: Int) -> Area {
            switch orientation {
            case 2: return Area(x: 1 - x - width, y: y, width: width, height: height)
            case 3: return Area(x: 1 - x - width, y: 1 - y - height, width: width, height: height)
            case 4: return Area(x: x, y: 1 - y - height, width: width, height: height)
            case 5: return Area(x: y, y: x, width: height, height: width)
            case 6: return Area(x: 1 - y - height, y: x, width: height, height: width)
            case 7: return Area(x: 1 - y - height, y: 1 - x - width, width: height, height: width)
            case 8: return Area(x: y, y: 1 - x - width, width: height, height: width)
            default: return self
            }
        }
    }

    public init() {}

    /// The middle of what was in focus.
    public var focusPoint: (x: Double, y: Double)? {
        guard !focusAreas.isEmpty else { return nil }
        let count = Double(focusAreas.count)
        return (focusAreas.map(\.centerX).reduce(0, +) / count, focusAreas.map(\.centerY).reduce(0, +) / count)
    }

    // MARK: Words

    /// "1/250 s", "f/2.8", "ISO 400", "50 mm", in the order photographers say them.
    public var exposure: [String] {
        [shutter.map(Self.shutterText), aperture.map { "f/\(Self.short($0))" }, iso.map { loc("ISO \($0)") },
         focalLength.map { "\(Self.short($0)) mm" }].compactMap { $0 }
    }

    static func shutterText(_ seconds: Double) -> String {
        guard seconds > 0 else { return "0 s" }
        return seconds < 0.3 ? "1/\(Int((1 / seconds).rounded())) s" : "\(short(seconds)) s"
    }

    static func short(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded))" : "\(rounded)"
    }

    /// "Canon EOS R5" is "EOS R5" in a list.
    public var shortCamera: String? {
        camera.map { $0.hasPrefix("Canon ") ? String($0.dropFirst(6)) : $0 }
    }

    // MARK: Reading tags

    mutating func readMain(_ block: TIFFBlock, _ tags: TIFFBlock.Tags) {
        camera = block.text(tags[0x0110]) ?? camera
        if let turn = block.integer(tags[0x0112]), (1...8).contains(turn) { orientation = turn }
        if taken == nil { taken = Self.date(block.text(tags[0x0132]), nil) }
    }

    mutating func readExif(_ block: TIFFBlock, _ tags: TIFFBlock.Tags) {
        taken = Self.date(block.text(tags[0x9003]), block.text(tags[0x9291])) ?? taken
        lens = block.text(tags[0xA434]) ?? lens
        shutter = block.number(tags[0x829A]) ?? shutter
        aperture = block.number(tags[0x829D]).flatMap { $0 > 0 ? $0 : nil } ?? aperture
        focalLength = block.number(tags[0x920A]).flatMap { $0 > 0 ? $0 : nil } ?? focalLength
        exposureBias = block.number(tags[0x9204]) ?? exposureBias
        // Above 65,535 the first tag is full, and the true value is in a longer one.
        if let value = block.integer(tags[0x8827]) { iso = value == 65_535 ? block.integer(tags[0x8832]) ?? value : value }
        isAdobeRGB = [2, 65_535].contains(block.integer(tags[0xA001]) ?? 1)
        if width == nil { width = block.integer(tags[0xA002]) }
        if height == nil { height = block.integer(tags[0xA003]) }
    }

    /// Canon's own notes hold the focus areas, measured from the middle of the picture with up as positive.
    mutating func readCanon(_ block: TIFFBlock, _ tags: TIFFBlock.Tags) {
        guard focusAreas.isEmpty, let entry = tags[0x0026] ?? tags[0x003C], entry.count > 8 else { return }
        func value(_ index: Int) -> Int? { index < entry.count ? block.bytes.u16(entry.place + index * 2) : nil }
        func signed(_ index: Int) -> Int? { index < entry.count ? block.bytes.s16(entry.place + index * 2) : nil }
        guard let points = value(2), points > 0, points <= 2000, let wide = value(6), let high = value(7), wide > 0, high > 0 else { return }
        let inFocus = 8 + points * 4
        for point in 0..<min(points, value(3) ?? points) {
            guard let bits = value(inFocus + point / 16) else { return }
            guard bits >> (point % 16) & 1 == 1, let w = signed(8 + point), let h = signed(8 + points + point),
                  let x = signed(8 + points * 2 + point), let y = signed(8 + points * 3 + point), w > 0, h > 0 else { continue }
            let (partW, partH) = (Double(w) / Double(wide), Double(h) / Double(high))
            focusAreas.append(Area(x: 0.5 + Double(x) / Double(wide) - partW / 2, y: 0.5 - Double(y) / Double(high) - partH / 2,
                                   width: partW, height: partH))
        }
    }

    /// Sizes and focus areas are written as the sensor saw them.
    mutating func turnUpright() {
        focusAreas = focusAreas.map { $0.turned(orientation) }
        if orientation >= 5 { (width, height) = (height, width) }
    }

    /// "2026:12:24 10:15:30" and the digits after the second.
    static func date(_ text: String?, _ fraction: String?) -> Date? {
        guard let parts = text?.split(whereSeparator: { ": ".contains($0) }).compactMap({ Int($0) }), parts.count >= 6,
              parts[0] > 1970, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2],
                                                      hour: parts[3], minute: parts[4], second: parts[5]))
        let digits = fraction?.prefix { $0.isNumber } ?? ""
        return date?.addingTimeInterval(Double("0.\(digits)") ?? 0)
    }
}
