import Foundation

/// What can be set on a camera, whatever its maker calls it.
public enum CameraSetting: String, Codable, CaseIterable, Sendable {
    case mode, shutterSpeed, aperture, iso, exposureCompensation
    case whiteBalance, kelvin
    case quality, metering, drive, pictureStyle
    case focusMode, focusArea
}

/// One value of a setting in the units photographers use, so that a saved setup made with one
/// camera can be used on another.
public struct SettingValue: Codable, Sendable, Hashable {
    /// As it is shown: "1/125", "f/2.8", "Daylight".
    public let name: String
    /// Seconds, f-number, ISO, stops or kelvin. Nil for words, and for "Auto".
    public let amount: Double?

    public init(_ name: String, amount: Double? = nil) {
        self.name = name
        self.amount = amount
    }

    /// Two cameras can round the same value differently, so the name decides.
    public static func == (a: SettingValue, b: SettingValue) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }

    /// How bright the value makes the photo, in stops. Only differences mean anything.
    public func stops(in setting: CameraSetting) -> Double? {
        guard let amount else { return nil }
        switch setting {
        case .shutterSpeed, .iso: return amount > 0 ? log2(amount) : nil
        case .aperture: return amount > 0 ? -2 * log2(amount) : nil
        case .exposureCompensation: return amount
        default: return nil
        }
    }

    /// Whether this is one of the full stops that photographers count in.
    public func isFullStop(in setting: CameraSetting) -> Bool {
        guard var stops = stops(in: setting) else { return amount == nil }
        if setting == .iso { stops -= log2(100) }
        return abs(stops - stops.rounded()) < 0.16
    }
}

extension Array where Element == SettingValue {
    /// The value itself if the camera offers it, or else the nearest one.
    public func closest(to wanted: SettingValue, in setting: CameraSetting) -> SettingValue? {
        if let same = first(where: { $0 == wanted }) { return same }
        guard let target = wanted.stops(in: setting) ?? wanted.amount else { return nil }
        let distances = compactMap { value in (value.stops(in: setting) ?? value.amount).map { (value, abs($0 - target)) } }
        return distances.min { $0.1 < $1.1 }?.0
    }
}
