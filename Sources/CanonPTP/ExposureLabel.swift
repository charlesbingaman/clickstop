import Foundation

/// Turns Canon's coded exposure values into the labels photographers use.
public enum ExposureLabel {
    public static func text(for value: UInt32, of property: CanonProperty) -> String {
        switch property {
        case .shutterSpeed: return shutter[value] ?? unknown(value)
        case .aperture: return aperture[value].map { "f/" + $0 } ?? (value == 0 ? "Auto" : unknown(value))
        case .iso: return iso[value] ?? unknown(value)
        case .exposureCompensation: return compensation(value)
        case .whiteBalance: return whiteBalance[value] ?? "Custom \(value)"
        case .exposureMode: return mode[value] ?? "Mode \(value)"
        default: return String(value)
        }
    }

    private static func unknown(_ value: UInt32) -> String { "?" + String(value, radix: 16) }

    /// A signed byte in eighths of a stop, where 3 and 5 stand for thirds.
    private static func compensation(_ value: UInt32) -> String {
        let eighths = Int(Int8(truncatingIfNeeded: value))
        guard eighths != 0 else { return "0" }
        let fraction = [0: ".0", 3: ".3", 4: ".5", 5: ".7"][abs(eighths) % 8] ?? unknown(value)
        return (eighths < 0 ? "-" : "+") + String(abs(eighths) / 8) + fraction
    }

    static let whiteBalance: [UInt32: String] = [
        0: "Auto", 1: "Daylight", 2: "Cloudy", 3: "Tungsten", 4: "Fluorescent", 5: "Flash", 6: "Custom",
        8: "Shade", 9: "Kelvin", 23: "Auto white",
    ]
    static let mode: [UInt32: String] = [
        0: "P", 1: "Tv", 2: "Av", 3: "M", 4: "Bulb", 7: "C1", 0x10: "C2", 0x11: "C3", 0x14: "Movie", 0x16: "A+", 0x37: "Fv",
    ]
    static let shutter: [UInt32: String] = [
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
        0x9C: "1/6000", 0x9D: "1/6400", 0xA0: "1/8000", 0xA8: "1/16000",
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
