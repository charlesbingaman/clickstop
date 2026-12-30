import Foundation
import Words

/// Everything else the camera wrote about a photo, read only when someone asks for it.
/// `PhotoFacts` holds what every photo in the library needs at any time.
public struct PhotoDetails: Equatable, Sendable {
    public var program: String?
    public var metering: String?
    public var flash: String?
    public var whiteBalance: String?
    public var pictureStyle: String?
    /// Of the finished pictures. A RAW has none until it is developed.
    public var colorSpace: String?
    public var serialNumber: String?
    public var lensSerialNumber: String?
    public var firmware: String?
    public var artist: String?
    public var copyright: String?

    public init() {}

    /// Nil if the file cannot be read, or only macOS understands it.
    public init?(_ url: URL) {
        guard let photo = PhotoFile(url, isDetailed: true), photo.isUnderstood, let details = photo.details else { return nil }
        self = details
    }

    // MARK: Words

    /// The numbers are the ones Exif uses.
    public static func program(_ number: Int) -> String? {
        [1: loc("Manual (M)"), 2: loc("Program (P)"), 3: loc("Aperture priority (Av)"), 4: loc("Shutter priority (Tv)"), 9: loc("Bulb (B)")][number]
    }

    public static func metering(_ number: Int) -> String? {
        [1: loc("Average"), 2: loc("Center-weighted"), 3: loc("Spot"), 4: loc("Multi-spot"), 5: loc("Evaluative"), 6: loc("Partial")][number]
    }

    public static func flash(_ bits: Int) -> String {
        if bits & 1 == 1 { return loc("Fired") }
        return bits & 0x20 != 0 ? loc("None") : loc("Did not fire")
    }

    public static func whiteBalance(isManual: Bool) -> String { isManual ? loc("Set by hand") : loc("Auto") }

    /// Canon cameras and most others write 65,535 for Adobe RGB. An editor means a profile of its own with it.
    public static func colorSpace(_ number: Int, isFromCamera: Bool) -> String? {
        switch number {
        case 1: return "sRGB"
        case 2: return loc("Adobe RGB")
        case 65_535: return isFromCamera ? loc("Adobe RGB") : nil
        default: return nil
        }
    }

    private static func isCamera(_ model: String) -> Bool { [loc("Canon"), loc("ILCE-"), loc("ILX-"), loc("ILME-"), loc("ZV-"), loc("NEX-"), loc("DSC-")].contains { model.hasPrefix($0) } }

    /// Cameras fill the place with zeros if a lens has no number.
    public static func serial(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), text.contains(where: { $0 != "0" }) else { return nil }
        return text
    }

    // MARK: Reading tags

    mutating func readMain(_ block: TIFFBlock, _ tags: TIFFBlock.Tags) {
        func words(_ tag: Int) -> String? { block.text(tags[tag])?.trimmingCharacters(in: .whitespaces).nonEmpty }
        artist = words(0x013B) ?? artist
        copyright = words(0x8298) ?? copyright
    }

    mutating func readExif(_ block: TIFFBlock, _ tags: TIFFBlock.Tags, camera: String?) {
        program = block.integer(tags[0x8822]).flatMap(Self.program) ?? program
        metering = block.integer(tags[0x9207]).flatMap(Self.metering) ?? metering
        flash = block.integer(tags[0x9209]).map(Self.flash) ?? flash
        whiteBalance = block.integer(tags[0xA403]).map { Self.whiteBalance(isManual: $0 == 1) } ?? whiteBalance
        colorSpace = block.integer(tags[0xA001]).flatMap { Self.colorSpace($0, isFromCamera: camera.map(Self.isCamera) == true) } ?? colorSpace
        serialNumber = Self.serial(block.text(tags[0xA431])) ?? serialNumber
        lensSerialNumber = Self.serial(block.text(tags[0xA435])) ?? lensSerialNumber
    }

    /// Canon's own notes say more than Exif: Fv has no number there, and white balance is only automatic or not.
    mutating func readCanon(_ block: TIFFBlock, _ tags: TIFFBlock.Tags) {
        func value(_ tag: Int, _ index: Int) -> Int? {
            guard let entry = tags[tag], entry.type == 3 || entry.type == 8, index < entry.count else { return nil }
            return block.bytes.s16(entry.place + index * 2)
        }
        let programs = [1: loc("Program (P)"), 2: loc("Shutter priority (Tv)"), 3: loc("Aperture priority (Av)"), 4: loc("Manual (M)"), 7: loc("Bulb (B)"), 8: loc("Flexible priority (Fv)")]
        program = value(0x0001, 20).flatMap { programs[$0] } ?? program
        let kelvin = value(0x00A0, 9)
        // The R5 leaves the first place at -1 and fills in only the second.
        if let number = [value(0x00A0, 8), value(0x0004, 7)].compactMap({ $0 }).first(where: { $0 >= 0 }), let name = Self.whiteBalances[number] {
            whiteBalance = number == 9 ? kelvin.map { "\($0) K" } ?? name : name
        }
        pictureStyle = value(0x00A0, 10).flatMap { Self.pictureStyles[$0] } ?? pictureStyle
        firmware = block.text(tags[0x0007])?.replacingOccurrences(of: "Firmware Version", with: "").replacingOccurrences(of: "Firmware", with: "")
            .trimmingCharacters(in: .whitespaces).nonEmpty ?? firmware
    }

    private static let whiteBalances: [Int: String] = [
        0: loc("Auto"), 1: loc("Daylight"), 2: loc("Cloudy"), 3: loc("Tungsten"), 4: loc("Fluorescent"), 5: loc("Flash"), 6: loc("Custom"), 8: loc("Shade"), 9: loc("Color temperature"),
        14: loc("Daylight fluorescent"), 15: loc("Custom 1"), 16: loc("Custom 2"), 17: loc("Underwater"), 18: loc("Custom 3"), 19: loc("Custom 4"), 23: loc("Auto, white priority"),
    ]

    private static let pictureStyles: [Int: String] = [
        0x21: loc("User defined 1"), 0x22: loc("User defined 2"), 0x23: loc("User defined 3"), 0x81: loc("Standard"), 0x82: loc("Portrait"), 0x83: loc("Landscape"),
        0x84: loc("Neutral"), 0x85: loc("Faithful"), 0x86: loc("Monochrome"), 0x87: loc("Auto"), 0x88: loc("Fine Detail"),
    ]
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
