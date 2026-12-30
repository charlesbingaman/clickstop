import Foundation
import Words

/// What can be set on a camera, whatever its maker calls it.
public enum CameraSetting: String, Codable, CaseIterable, Sendable {
    case mode, shutterSpeed, aperture, iso, exposureCompensation
    case whiteBalance, kelvin
    case quality, metering, drive, pictureStyle
    case focusMode, focusArea
    case colorSpace, aspectRatio, noiseReduction, autoLighting
    case shutterType, silentShutter, continuousFocus
    case reviewTime, autoPowerOff
}

/// One value of a setting in the units photographers use, so that a saved setup made with one
/// camera can be used on another.
public struct SettingValue: Codable, Sendable, Hashable {
    /// As it is shown: "1/125", "f/2.8", "Daylight".
    public let name: String
    /// Seconds, f-number, ISO, stops or kelvin. Nil for words, and for "Auto".
    public let amount: Double?

    /// The name in the language of the app: "Tageslicht". Only for showing. A camera, a script and a saved setup know the name.
    public var title: String { amount != nil && name.first?.isNumber == true ? name : name.components(separatedBy: " + ").map { loc(key: $0) }.joined(separator: " + ") }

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
    /// - Parameter limit: how far away the nearest one may be, in stops, or in kelvin.
    public func closest(to wanted: SettingValue, in setting: CameraSetting, within limit: Double = .infinity) -> SettingValue? {
        if let same = first(where: { $0 == wanted }) { return same }
        guard let target = wanted.stops(in: setting) ?? wanted.amount else { return nil }
        let distances = compactMap { value in (value.stops(in: setting) ?? value.amount).map { (value, abs($0 - target)) } }
        return distances.min { $0.1 < $1.1 }.flatMap { $0.1 <= limit ? $0.0 : nil }
    }

    /// What someone means who types into a dial: "1/250" or "250" for the speed, "2s" for two
    /// seconds, "f2.8" or "2.8", "-1.3", "5600K", or the start of a word.
    /// - Parameter limit: how far the camera's nearest value may be from a number, in stops, or in kelvin.
    public func typed(_ text: String, in setting: CameraSetting, within limit: Double = .infinity) -> SettingValue? {
        let text = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ",", with: ".")
        guard !text.isEmpty else { return nil }
        if let same = first(where: { $0.name.lowercased() == text }) ?? first(where: { $0.title.lowercased() == text }) { return same }
        let bare = text.filter { "0123456789./-".contains($0) }
        let parts = bare.split(separator: "/", omittingEmptySubsequences: false).map { Double($0) }
        let hasWord = text.contains { $0.isLetter && !"fkse".contains($0) }
        if !hasWord, let first = parts.first ?? nil {
            var amount = first
            if parts.count == 2, let second = parts[1], second > 0 {
                amount /= second
            } else if parts.count > 1 {
                // A slash after an f, as in f/2.8, leaves an empty first part and does not come here.
                return nil
            } else if setting == .shutterSpeed, amount >= 2, !text.contains("s"), !text.contains("\"") {
                amount = 1 / amount
            }
            return closest(to: SettingValue(text, amount: amount), in: setting, within: limit).flatMap { $0.amount == nil ? nil : $0 }
        }
        if setting == .aperture, parts.count == 2, let amount = parts[1] { return closest(to: SettingValue(text, amount: amount), in: setting, within: limit) }
        guard text.contains(where: \.isLetter) else { return nil }
        return first { $0.name.lowercased().hasPrefix(text) } ?? first { $0.name.lowercased().contains(text) } ?? first { $0.title.lowercased().contains(text) }
    }
}
