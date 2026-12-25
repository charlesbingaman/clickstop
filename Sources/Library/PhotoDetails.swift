import Foundation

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
        [1: "Manual (M)", 2: "Program (P)", 3: "Aperture priority (Av)", 4: "Shutter priority (Tv)", 9: "Bulb (B)"][number]
    }

    public static func metering(_ number: Int) -> String? {
        [1: "Average", 2: "Center-weighted", 3: "Spot", 4: "Multi-spot", 5: "Evaluative", 6: "Partial"][number]
    }

    public static func flash(_ bits: Int) -> String {
        if bits & 1 == 1 { return "Fired" }
        return bits & 0x20 != 0 ? "None" : "Did not fire"
    }

    public static func whiteBalance(isManual: Bool) -> String { isManual ? "Set by hand" : "Auto" }

    /// Canon cameras and most others write 65,535 for Adobe RGB. An editor means a profile of its own with it.
    public static func colorSpace(_ number: Int, isFromCamera: Bool) -> String? {
        switch number {
        case 1: return "sRGB"
        case 2: return "Adobe RGB"
        case 65_535: return isFromCamera ? "Adobe RGB" : nil
        default: return nil
        }
    }

    private static func isCamera(_ model: String) -> Bool { ["Canon", "ILCE-", "ILX-", "ILME-", "ZV-", "NEX-", "DSC-"].contains { model.hasPrefix($0) } }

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
        let programs = [1: "Program (P)", 2: "Shutter priority (Tv)", 3: "Aperture priority (Av)", 4: "Manual (M)", 7: "Bulb (B)", 8: "Flexible priority (Fv)"]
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
        0: "Auto", 1: "Daylight", 2: "Cloudy", 3: "Tungsten", 4: "Fluorescent", 5: "Flash", 6: "Custom", 8: "Shade", 9: "Color temperature",
        14: "Daylight fluorescent", 15: "Custom 1", 16: "Custom 2", 17: "Underwater", 18: "Custom 3", 19: "Custom 4", 23: "Auto, white priority",
    ]

    private static let pictureStyles: [Int: String] = [
        0x21: "User defined 1", 0x22: "User defined 2", 0x23: "User defined 3", 0x81: "Standard", 0x82: "Portrait", 0x83: "Landscape",
        0x84: "Neutral", 0x85: "Faithful", 0x86: "Monochrome", 0x87: "Auto", 0x88: "Fine Detail",
    ]
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
