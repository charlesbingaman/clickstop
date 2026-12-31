import Cameras
import Foundation

/// Canon's codes for the values photographers use.
enum CanonValue {
    static func value(_ code: UInt32, of property: CanonProperty) -> SettingValue {
        switch property {
        case .shutterSpeed:
            return shutter[code].map { SettingValue($0, amount: seconds($0)) } ?? unknown(code)
        case .aperture:
            return aperture[code].map { SettingValue("f/" + $0, amount: Double($0)) } ?? (autoApertures.contains(code) ? .auto : unknown(code))
        case .iso: return iso[code].map { SettingValue($0, amount: Double($0)) } ?? unknown(code)
        case .exposureCompensation: return compensation(code)
        case .whiteBalance: return SettingValue(whiteBalance[code] ?? "White Balance \(code)")
        case .kelvin: return SettingValue("\(code) K", amount: Double(code))
        case .exposureMode, .modeDial: return SettingValue(mode[code] ?? "Mode \(code)")
        case .drive: return SettingValue(drive[code] ?? "Drive \(code)")
        case .metering: return SettingValue(metering[code] ?? "Metering \(code)")
        case .pictureStyle: return SettingValue(pictureStyle[code] ?? "Style \(code)")
        case .focusMode: return SettingValue(focusMode[code] ?? "Focus \(code)")
        case .focusArea: return SettingValue(focusArea[code] ?? "Area \(code)")
        case .quality: return SettingValue(ImageQuality(code: code).name)
        case .colorSpace: return SettingValue(colorSpace[code] ?? "Space \(code)")
        case .aspectRatio: return SettingValue(aspectRatio[code] ?? "Ratio \(code)")
        case .noiseReduction: return SettingValue(noiseReduction[code] ?? "Level \(code)")
        // The other bytes say whether it also works on M.
        case .autoLighting: return SettingValue(autoLighting[code & 0xFF] ?? "Level \(code & 0xFF)")
        case .shutterType: return SettingValue(shutterType[code] ?? "Type \(code)")
        case .silentShutter, .continuousFocus: return SettingValue(code == 0 ? "Off" : "On")
        case .reviewTime: return SettingValue(code == 0 ? "Off" : code == 0xFF ? "Hold" : "\(code) s", amount: Double(code))
        case .autoPowerOff: return powerOff(code)
        default: return SettingValue(String(code), amount: Double(code))
        }
    }

    /// An EOS R5 offers FF, but only on Fv.
    private static let autoApertures: Set<UInt32> = [0, 0xB0, 0xFF, 0xFFFF]

    /// The code that leaves a setting to the camera on Fv. An EOS R5 has another one for each: its lists begin with 4 for
    /// the shutter speed, with FF for the aperture and with 0 for the ISO. Where no known one is offered, a single code
    /// without a name is taken for it.
    static func autoCode(of property: CanonProperty, offered: [UInt32]) -> UInt32 {
        // In other modes this one is Bulb, which Fv does not have.
        if property == .shutterSpeed, offered.contains(4) { return 4 }
        if let known = offered.first(where: { value($0, of: property).isAuto }) { return known }
        let nameless = offered.filter { !isNamed($0, of: property) }
        return nameless.count == 1 ? nameless[0] : 0
    }

    /// Whether a value has a name here. One without shows its number, such as "Type 2".
    static func isNamed(_ code: UInt32, of property: CanonProperty) -> Bool {
        if property == .quality { return !ImageQuality(code: code).name.contains("Size ") }
        if property == .autoLighting { return autoLighting[code & 0xFF] != nil }
        return tables[property].map { $0[code] != nil || property == .aperture && autoApertures.contains(code) } ?? true
    }

    /// The meter counts more finely than the values that can be set, so the nearest one is taken.
    static func metered(_ code: UInt32, of property: CanonProperty) -> SettingValue? {
        guard code != 0, let table = tables[property] else { return nil }
        let known = table.keys.filter { value($0, of: property).amount != nil }
        guard let nearest = known.min(by: { (abs(Int($0) - Int(code)), $0) < (abs(Int($1) - Int(code)), $1) }),
              abs(Int(nearest) - Int(code)) <= 2 else { return nil }
        return value(nearest, of: property)
    }

    /// Every third of a stop between two codes, for a value that only the camera can turn. Empty if they cannot be the ends of a scale.
    static func scale(between ends: [UInt32], of property: CanonProperty) -> [SettingValue] {
        guard ends.count == 2, let table = tables[property], let low = ends.min(), let high = ends.max(), low < high else { return [] }
        guard ends.allSatisfy({ value($0, of: property).amount != nil }) else { return [] }
        let codes = table.keys.filter { (low...high).contains($0) && ([0, 3, 5].contains($0 % 8) || ends.contains($0)) }.sorted()
        var scale: [SettingValue] = []
        for value in codes.map({ value($0, of: property) }) where value.amount != nil && value.name != scale.last?.name { scale.append(value) }
        return scale
    }

    /// The code for a value, from what the camera offers if it said so.
    static func code(for value: SettingValue, of property: CanonProperty, offered: [UInt32]) -> UInt32? {
        if let code = offered.first(where: { self.value($0, of: property) == value }) { return code }
        // Not every body lists what it takes.
        if property == .kelvin { return value.amount.map { UInt32($0) } }
        if property == .aperture, value.isAuto { return 0 }
        return tables[property]?.keys.sorted().first { self.value($0, of: property) == value }
    }

    private static let tables: [CanonProperty: [UInt32: String]] = [
        .shutterSpeed: shutter, .aperture: aperture, .iso: iso, .whiteBalance: whiteBalance, .exposureMode: mode, .drive: drive,
        .metering: metering, .pictureStyle: pictureStyle, .focusMode: focusMode, .focusArea: focusArea,
        .colorSpace: colorSpace, .aspectRatio: aspectRatio, .noiseReduction: noiseReduction, .shutterType: shutterType,
        .silentShutter: [0: "Off", 1: "On"], .continuousFocus: [0: "Off", 1: "On"],
    ]

    private static func unknown(_ code: UInt32) -> SettingValue { SettingValue("?" + String(code, radix: 16)) }

    private static func powerOff(_ code: UInt32) -> SettingValue {
        guard code != 0, code != .max else { return SettingValue("Never") }
        return SettingValue(code < 60 ? "\(code) s" : "\(code / 60) min", amount: Double(code))
    }

    private static func seconds(_ name: String) -> Double? {
        if name.hasSuffix("\"") { return Double(name.dropLast()) }
        return name.hasPrefix("1/") ? Double(name.dropFirst(2)).map { 1 / $0 } : nil
    }

    /// A signed byte in eighths of a stop, where 3 and 5 stand for thirds.
    private static func compensation(_ code: UInt32) -> SettingValue {
        let eighths = Int(Int8(truncatingIfNeeded: code))
        guard eighths != 0 else { return SettingValue("0", amount: 0) }
        guard let (digits, part) = [0: (".0", 0), 3: (".3", 1.0 / 3), 4: (".5", 0.5), 5: (".7", 2.0 / 3)][abs(eighths) % 8] else { return unknown(code) }
        let whole = abs(eighths) / 8
        return SettingValue((eighths < 0 ? "-" : "+") + String(whole) + digits, amount: (Double(whole) + part) * (eighths < 0 ? -1 : 1))
    }

    static let drive: [UInt32: String] = [
        0: "Single", 1: "Continuous", 2: "Movie", 4: "Continuous High", 5: "Continuous Low", 6: "Single Silent", 7: "Continuous After Timer",
        0x10: "Timer 10 s", 0x11: "Timer 2 s", 0x12: "Continuous High+", 0x13: "Single Silent", 0x14: "Continuous Silent",
        0x15: "Continuous High Silent", 0x16: "Continuous Low Silent",
    ]
    static let colorSpace: [UInt32: String] = [1: "sRGB", 2: "Adobe RGB"]
    static let aspectRatio: [UInt32: String] = [0: "3:2", 1: "1:1", 2: "4:3", 7: "16:9", 0xD: "1.6x Crop"]
    static let noiseReduction: [UInt32: String] = [0: "Off", 1: "Low", 2: "Standard", 3: "High", 4: "Multi Shot"]
    static let autoLighting: [UInt32: String] = [0: "Standard", 1: "Low", 2: "High", 3: "Off"]
    /// 2 is not in libgphoto2. It was seen on an EOS R5 with its mechanical shutter on.
    static let shutterType: [UInt32: String] = [0: "Elec. 1st Curtain", 2: "Mechanical", 3: "Electronic"]
    static let metering: [UInt32: String] = [
        0: "Center-Weighted", 1: "Spot", 2: "Average", 3: "Evaluative", 4: "Partial", 5: "Center-Weighted Average",
    ]
    static let pictureStyle: [UInt32: String] = [
        0x81: "Standard", 0x82: "Portrait", 0x83: "Landscape", 0x84: "Neutral", 0x85: "Faithful", 0x86: "Monochrome",
        0x87: "Auto", 0x88: "Fine Detail", 0x21: "User 1", 0x22: "User 2", 0x23: "User 3",
    ]
    static let focusMode: [UInt32: String] = [0: "One Shot", 1: "Servo", 2: "AI Focus", 3: "Manual"]
    static let focusArea: [UInt32: String] = [
        0: "Quick", 1: "1 Point", 2: "Face and Tracking", 3: "Multi", 4: "Zone", 5: "Expand Cross", 6: "Expand Around",
        7: "Large Zone Wide", 8: "Large Zone Tall", 9: "Catch", 10: "Spot", 11: "Flexible Zone 1", 12: "Flexible Zone 2",
        13: "Flexible Zone 3", 14: "Whole Area",
    ]
    static let whiteBalance: [UInt32: String] = [
        0: "Auto", 1: "Daylight", 2: "Cloudy", 3: "Tungsten", 4: "Fluorescent", 5: "Flash", 6: "Custom",
        8: "Shade", 9: "Kelvin", 10: "PC 1", 11: "PC 2", 12: "PC 3", 15: "Custom 2", 16: "Custom 3", 18: "Custom 4", 19: "Custom 5",
        20: "PC 4", 21: "PC 5", 23: "White Priority",
    ]
    static let mode: [UInt32: String] = [
        0: "P", 1: "Tv", 2: "Av", 3: "M", 4: "Bulb", 7: "C1", 9: "Full Auto", 0xA: "Night Portrait", 0xB: "Sports", 0xC: "Portrait",
        0xD: "Landscape", 0xE: "Close-up", 0xF: "Flash Off", 0x10: "C2", 0x11: "C3", 0x13: "CA", 0x14: "Movie", 0x16: "A+", 0x19: "SCN",
        0x37: "Fv",
    ]
    /// Eight codes are one stop. The ones above 1/16000 follow from that, for electronic shutters, and were not seen yet.
    static let shutter: [UInt32: String] = [
        0x00: "Auto",
        0x04: "Bulb", 0x0C: "Bulb", 0x10: "30\"", 0x13: "25\"", 0x14: "20\"", 0x15: "20\"",
        0x18: "15\"", 0x1B: "13\"", 0x1C: "10\"", 0x1D: "10\"", 0x20: "8\"", 0x23: "6.3\"",
        0x24: "6\"", 0x25: "5\"", 0x28: "4\"", 0x2B: "3.2\"", 0x2C: "3\"", 0x2D: "2.5\"",
        0x30: "2\"", 0x33: "1.6\"", 0x34: "1.5\"", 0x35: "1.3\"", 0x38: "1\"", 0x3B: "0.8\"",
        0x3C: "0.7\"", 0x3D: "0.6\"", 0x40: "0.5\"", 0x43: "0.4\"", 0x44: "0.3\"", 0x45: "0.3\"",
        0x48: "1/4", 0x4B: "1/5", 0x4C: "1/6", 0x4D: "1/6", 0x50: "1/8", 0x53: "1/10",
        0x54: "1/10", 0x55: "1/13", 0x58: "1/15", 0x5B: "1/20", 0x5C: "1/20", 0x5D: "1/25",
        0x60: "1/30", 0x63: "1/40", 0x64: "1/45", 0x65: "1/50", 0x68: "1/60", 0x6B: "1/80",
        0x6C: "1/90", 0x6D: "1/100", 0x70: "1/125", 0x73: "1/160", 0x74: "1/180", 0x75: "1/200",
        0x78: "1/250", 0x7B: "1/320", 0x7C: "1/350", 0x7D: "1/400", 0x80: "1/500", 0x83: "1/640",
        0x84: "1/750", 0x85: "1/800", 0x88: "1/1000", 0x8B: "1/1250", 0x8C: "1/1500", 0x8D: "1/1600",
        0x90: "1/2000", 0x93: "1/2500", 0x94: "1/3000", 0x95: "1/3200", 0x98: "1/4000", 0x9B: "1/5000",
        0x9C: "1/6000", 0x9D: "1/6400", 0xA0: "1/8000", 0xA3: "1/10000", 0xA5: "1/12800", 0xA8: "1/16000",
        0xAB: "1/20000", 0xAD: "1/25600", 0xB0: "1/32000", 0xB3: "1/40000", 0xB5: "1/51200", 0xB8: "1/64000",
    ]
    static let aperture: [UInt32: String] = [
        0x08: "1", 0x0B: "1.1", 0x0C: "1.2", 0x0D: "1.2", 0x10: "1.4", 0x13: "1.6",
        0x14: "1.8", 0x15: "1.8", 0x18: "2", 0x1B: "2.2", 0x1C: "2.5", 0x1D: "2.5",
        0x20: "2.8", 0x23: "3.2", 0x24: "3.5", 0x25: "3.5", 0x28: "4", 0x2B: "4.5",
        0x2C: "4.5", 0x2D: "5", 0x30: "5.6", 0x33: "6.3", 0x34: "6.7", 0x35: "7.1",
        0x38: "8", 0x3B: "9", 0x3C: "9.5", 0x3D: "10", 0x40: "11", 0x43: "13",
        0x44: "13", 0x45: "14", 0x48: "16", 0x4B: "18", 0x4C: "19", 0x4D: "20",
        0x50: "22", 0x53: "25", 0x54: "27", 0x55: "29", 0x58: "32", 0x5B: "36",
        0x5C: "38", 0x5D: "40", 0x60: "45", 0x63: "51", 0x64: "54", 0x65: "57",
        0x68: "64", 0x6B: "72", 0x6C: "76", 0x6D: "81", 0x70: "91",
    ]
    static let iso: [UInt32: String] = [
        0x00: "Auto", 0x28: "6", 0x30: "12", 0x38: "25", 0x40: "50", 0x43: "64",
        0x45: "80", 0x48: "100", 0x4B: "125", 0x4D: "160", 0x50: "200", 0x53: "250",
        0x55: "320", 0x58: "400", 0x5B: "500", 0x5D: "640", 0x60: "800", 0x63: "1000",
        0x65: "1250", 0x68: "1600", 0x6B: "2000", 0x6D: "2500", 0x70: "3200", 0x73: "4000",
        0x75: "5000", 0x78: "6400", 0x7B: "8000", 0x7D: "10000", 0x80: "12800", 0x83: "16000",
        0x85: "20000", 0x88: "25600", 0x8B: "32000", 0x8D: "40000", 0x90: "51200", 0x93: "64000",
        0x95: "80000", 0x98: "102400", 0xA0: "204800", 0xA8: "409600", 0xB0: "819200",
    ]
}

/// What the camera writes for each photo: a RAW, a JPEG or both.
struct ImageQuality: Equatable {
    struct File: Equatable {
        let isRaw: Bool
        let size: UInt32
        let compression: UInt32

        var name: String {
            if isRaw { return (compression == 3 ? "c" : [1: "m", 2: "s"][size] ?? "") + "RAW" }
            let sizes: [UInt32: String] = [0: "Large", 1: "Medium", 2: "Small", 5: "Medium 1", 6: "Medium 2",
                                           0xE: "Small 1", 0xF: "Small 2", 0x10: "Small 3"]
            return (sizes[size] ?? "Size \(size)") + ([2: " Normal", 3: " Fine"][compression] ?? "")
        }
    }

    let files: [File]

    var name: String { files.map(\.name).joined(separator: " + ") + (files.contains(where: \.isRaw) ? "" : " JPEG") }

    /// Reads one or two files, each a length, a kind, a size and a compression.
    init?(_ reader: ByteReader, at offset: inout Int) {
        guard let count = reader.u32(offset), (1...2).contains(count) else { return nil }
        offset += 4
        var files: [File] = []
        for _ in 0..<count {
            guard reader.u32(offset) == 16, let kind = reader.u32(offset + 4), let size = reader.u32(offset + 8), size < 64,
                  let compression = reader.u32(offset + 12), compression < 16 else { return nil }
            files.append(File(isRaw: kind == 6, size: size, compression: compression))
            offset += 16
        }
        self.files = files
    }

    /// Both files packed into one number, so that a quality is a value like all others.
    var code: UInt32 {
        files.enumerated().reduce(0) { code, item in
            let (index, file) = item
            return code | (0x8000 | (file.isRaw ? 0x4000 : 0) | file.size << 4 | file.compression) << (16 * UInt32(index))
        }
    }

    init(code: UInt32) {
        files = [code & 0xFFFF, code >> 16].filter { (part: UInt32) -> Bool in part & 0x8000 != 0 }.map { (part: UInt32) -> File in
            File(isRaw: part & 0x4000 != 0, size: part >> 4 & 0x3F, compression: part & 0xF)
        }
    }

    var data: Data {
        var data = Data()
        data.append(le: UInt32(files.count))
        for file in files { for word in [16, file.isRaw ? 6 : 1, file.size, file.compression] { data.append(le: word) } }
        return data
    }
}
