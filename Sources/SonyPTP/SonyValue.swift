import Foundation

/// Sony's codes in the words photographers use. Where other makers mean the same, the word is the same too, so that a
/// saved setup can move between cameras.
enum SonyValue {
    static func value(_ code: Int64, of property: SonyProperty) -> SettingValue? {
        switch property {
        case .shutterSpeed, .shutterSpeedDirect: return shutterSpeed(code)
        case .aperture:
            // Without a lens that talks to the camera.
            guard (1..<0xFFFE).contains(code) else { return nil }
            let number = Double(code) / 100
            return SettingValue("f/" + plain(number), amount: number)
        case .iso, .isoDirect: return iso(code)
        case .exposureCompensation, .exposureCompensationDirect: return compensation(code)
        case .kelvin: return code > 0 ? SettingValue("\(code) K", amount: Double(code)) : nil
        case .mode: return SettingValue(mode[code & 0xFFFF] ?? "Mode \(hex(code))")
        case .drive: return SettingValue(drive[code] ?? bracket(code) ?? "Drive \(hex(code))")
        case .whiteBalance: return SettingValue(whiteBalance[code] ?? "White Balance \(hex(code))")
        case .metering: return SettingValue(metering[code] ?? "Metering \(hex(code))")
        case .focusMode: return SettingValue(focusMode[code] ?? "Focus \(hex(code))")
        case .focusArea: return SettingValue(focusArea[code] ?? "Area \(hex(code))")
        case .aspectRatio: return SettingValue(aspectRatio[code] ?? "Ratio \(hex(code))")
        case .dynamicRange: return SettingValue(dynamicRange[code] ?? "Level \(hex(code))")
        case .shutterType: return SettingValue(shutterType[code] ?? "Type \(hex(code))")
        case .silentShutter: return SettingValue(code == 2 ? "On" : "Off")
        default: return SettingValue(String(code), amount: Double(code))
        }
    }

    /// Whether a value has a name here. One without shows its number.
    static func isNamed(_ code: Int64, of property: SonyProperty) -> Bool {
        let table: [Int64: String]? = [.mode: mode, .drive: drive, .whiteBalance: whiteBalance, .metering: metering, .focusMode: focusMode,
                                       .focusArea: focusArea, .aspectRatio: aspectRatio, .dynamicRange: dynamicRange, .shutterType: shutterType][property]
        return table.map { $0[property == .mode ? code & 0xFFFF : code] != nil || property == .drive && bracket(code) != nil } ?? true
    }

    private static func hex(_ code: Int64) -> String { String(code, radix: 16, uppercase: true) }

    /// "2.8", but "8" and not "8.0".
    private static func plain(_ number: Double) -> String { number == number.rounded() ? String(Int(number)) : String(number) }

    // MARK: Exposure

    static let bulb: Int64 = 0

    /// A fraction: the upper half of the number over the lower half.
    static func seconds(_ code: Int64) -> Double? {
        let top = code >> 16 & 0xFFFF, bottom = code & 0xFFFF
        return top > 0 && bottom > 0 && code != 0xFFFF_FFFF ? Double(top) / Double(bottom) : nil
    }

    private static func shutterSpeed(_ code: Int64) -> SettingValue? {
        if code == bulb { return SettingValue("Bulb") }
        guard let seconds = seconds(code) else { return nil }
        let top = code >> 16 & 0xFFFF, bottom = code & 0xFFFF
        if top == 1, bottom > 1 { return SettingValue("1/\(bottom)", amount: seconds) }
        return SettingValue(plain((seconds * 10).rounded() / 10) + "\"", amount: seconds)
    }

    /// The highest byte asks for several photos in one, against noise.
    private static func iso(_ code: Int64) -> SettingValue? {
        let number = code & 0xFF_FFFF, extra = code >> 24 & 0xFF
        guard number > 0 else { return nil }
        let suffix = [0: "", 1: " Multi Shot", 2: " Multi Shot High"][extra] ?? " \(hex(extra))"
        if number == 0xFF_FFFF { return extra == 0 ? .auto : SettingValue("Auto" + suffix) }
        return SettingValue("\(number)" + suffix, amount: Double(number))
    }

    /// In thousandths of a stop, with thirds as .3 and .7.
    private static func compensation(_ code: Int64) -> SettingValue? {
        // The camera lists 1 and 2 too. What they mean is not known.
        guard code == 0 || abs(code) >= 100 else { return nil }
        guard code != 0 else { return SettingValue("0", amount: 0) }
        let tenths = abs(code) / 100, whole = Double(tenths / 10)
        let part = [3: 1.0 / 3, 7: 2.0 / 3][tenths % 10] ?? Double(tenths % 10) / 10
        return SettingValue((code < 0 ? "-" : "+") + "\(tenths / 10).\(tenths % 10)", amount: (whole + part) * (code < 0 ? -1 : 1))
    }

    /// Every third of a stop, from the slowest. The older protocol has a dial for it but no list.
    static let shutterSpeeds: [Int64] = {
        let long: [(Int64, Int64)] = [(30, 1), (25, 1), (20, 1), (15, 1), (13, 1), (10, 1), (8, 1), (6, 1), (5, 1), (4, 1), (32, 10), (25, 10), (2, 1),
                                      (16, 10), (13, 10), (1, 1), (8, 10), (6, 10), (5, 10), (4, 10)]
        let short: [Int64] = [3, 4, 5, 6, 8, 10, 13, 15, 20, 25, 30, 40, 50, 60, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600,
                              2000, 2500, 3200, 4000, 5000, 6400, 8000]
        return (long + short.map { (1, $0) }).map { $0.0 << 16 | $0.1 }
    }()

    static let apertures: [Int64] = [100, 110, 120, 140, 160, 180, 200, 220, 250, 280, 320, 350, 400, 450, 500, 560, 630, 710, 800, 900, 1000, 1100, 1300,
                                     1400, 1600, 1800, 2000, 2200, 2500, 2900, 3200]

    // MARK: Words

    /// M, Av, Tv and P are the names that the whole app uses. On the camera, Av is A and Tv is S.
    static let mode: [Int64: String] = [
        1: "M", 2: "P", 3: "Av", 4: "Tv", 7: "Portrait", 0x8000: "Intelligent Auto", 0x8001: "Superior Auto", 0x8011: "Sports", 0x8012: "Sunset",
        0x8013: "Night Scene", 0x8014: "Landscape", 0x8015: "Macro", 0x8016: "Hand-Held Twilight", 0x8017: "Night Portrait", 0x8018: "Anti Motion Blur",
        0x8019: "Pet", 0x801A: "Gourmet", 0x801B: "Fireworks", 0x801C: "High Sensitivity", 0x8020: "Memory Recall", 0x8041: "Sweep Panorama",
        0x8050: "Movie P", 0x8051: "Movie Av", 0x8052: "Movie Tv", 0x8053: "Movie M", 0x8054: "Movie Scene",
    ]
    static let movieModes: ClosedRange<Int64> = 0x8050...0x8054
    /// What the switch for the shooting mode has a place for, in its order.
    static let modesToOffer: [Int64] = [1, 3, 4, 2]

    static let drive: [Int64: String] = [
        1: "Single", 2: "Continuous High", 0x8010: "Continuous High+", 0x8012: "Continuous Low", 0x8013: "Continuous", 0x8014: "Continuous Speed Priority",
        0x8015: "Continuous Medium", 0x8003: "Timer 5 s", 0x8004: "Timer 10 s", 0x8005: "Timer 2 s", 0x8008: "Timer 10 s, 3 Photos",
        0x8009: "Timer 10 s, 5 Photos", 0x800C: "Timer 5 s, 3 Photos", 0x800D: "Timer 5 s, 5 Photos", 0x800E: "Timer 2 s, 3 Photos",
        0x800F: "Timer 2 s, 5 Photos", 0x8018: "White Balance Bracket Low", 0x8028: "White Balance Bracket High", 0x8019: "DRO Bracket Low",
        0x8029: "DRO Bracket High",
    ]

    /// Read from its digits: 0x8537 is five photos, 0.3 stops apart, in one burst.
    private static func bracket(_ code: Int64) -> String? {
        let count = code >> 8 & 0xF, step = code >> 4 & 0xF, kind = code & 0xF
        guard code >> 12 == 8, [3, 5, 9].contains(count), (1...7).contains(step), [0, 1, 6, 7].contains(kind) else { return nil }
        return (kind % 2 == 1 ? "Continuous" : "Single") + " Bracket \(count) × " + (kind > 1 ? "0.\(step)" : "\(step).0")
    }

    static let whiteBalance: [Int64: String] = [
        2: "Auto", 4: "Daylight", 5: "Fluorescent", 6: "Tungsten", 7: "Flash", 0x8001: "Fluorescent Warm White", 0x8002: "Fluorescent Cool White",
        0x8003: "Fluorescent Day White", 0x8004: "Fluorescent Daylight", 0x8010: "Cloudy", 0x8011: "Shade", 0x8012: "Kelvin",
        0x8020: "Custom 1", 0x8021: "Custom 2", 0x8022: "Custom 3", 0x8023: "Custom", 0x8030: "Underwater",
    ]
    /// On bodies up to 2019, 1 is the camera's "Multi": they offer just this, Center and Spot.
    static let metering: [Int64: String] = [
        1: "Multi", 2: "Center-Weighted", 4: "Spot", 0x8001: "Multi", 0x8002: "Center-Weighted", 0x8003: "Average", 0x8004: "Spot", 0x8005: "Large Spot",
        0x8006: "Highlight",
    ]
    static let focusMode: [Int64: String] = [
        1: "Manual", 2: "AF-S", 3: "Macro", 0x8004: "AF-C", 0x8005: "AF-A", 0x8006: "DMF", 0x8007: "Manual Reverse", 0x8008: "AF-D", 0x8009: "Preset",
    ]
    static let focusArea: [Int64: String] = [
        1: "Wide", 2: "Zone", 3: "Center", 0x101: "Flexible Spot S", 0x102: "Flexible Spot M", 0x103: "Flexible Spot L", 0x104: "Expand Flexible Spot",
        0x201: "Tracking Wide", 0x202: "Tracking Zone", 0x203: "Tracking Center", 0x204: "Tracking Spot S", 0x205: "Tracking Spot M",
        0x206: "Tracking Spot L", 0x207: "Tracking Expand Spot",
    ]
    static let aspectRatio: [Int64: String] = [1: "3:2", 2: "16:9", 3: "4:3", 4: "1:1"]
    static let dynamicRange: [Int64: String] = [
        1: "Off", 2: "DRO", 0x10: "DRO+", 0x11: "DRO 1", 0x12: "DRO 2", 0x13: "DRO 3", 0x14: "DRO 4", 0x15: "DRO 5", 0x1F: "DRO Auto", 0x20: "HDR Auto",
        0x21: "HDR 1 EV", 0x22: "HDR 2 EV", 0x23: "HDR 3 EV", 0x24: "HDR 4 EV", 0x25: "HDR 5 EV", 0x26: "HDR 6 EV",
    ]
    static let shutterType: [Int64: String] = [1: "Auto", 2: "Mechanical", 3: "Electronic"]
}

/// RAW, JPEG and the size of the JPEG are up to three settings on a Sony, and one in the app.
struct SonyQuality: Hashable, Sendable {
    var isRaw: Bool
    /// 1 light, 2 standard, 3 fine, 4 extra fine. Nil without a JPEG.
    var jpeg: Int64?
    /// 1 large, 2 medium, 3 small.
    var size: Int64 = 1

    var name: String {
        guard let jpeg else { return "RAW" }
        let picture = "\([2: "Medium", 3: "Small"][size] ?? "Large") \([1: "Light", 2: "Standard", 4: "Extra Fine"][jpeg] ?? "Fine")"
        return isRaw ? "RAW + " + picture : picture + " JPEG"
    }

    /// From the one number that older bodies use for RAW and JPEG.
    init(compression: Int64, size: Int64) {
        isRaw = compression & 0xF0 != 0
        let level = compression & 0xF
        jpeg = level == 0 ? nil : level
        self.size = jpeg == nil ? 1 : size
    }

    /// From the two of newer ones, which count the JPEG's quality the other way round.
    init(format: Int64, jpegQuality: Int64, size: Int64) {
        isRaw = format != 3
        jpeg = format == 1 ? nil : 5 - min(max(jpegQuality, 1), 4)
        self.size = jpeg == nil ? 1 : size
    }

    var compression: Int64 { (isRaw ? 0x10 : 0) | (jpeg ?? 0) }
    var format: Int64 { jpeg == nil ? 1 : isRaw ? 2 : 3 }
    var jpegQuality: Int64 { 5 - (jpeg ?? 3) }
}
