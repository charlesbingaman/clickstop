import Foundation

/// Shutter speed, aperture and ISO can be left to the camera: by the shooting mode, or one by one with "Auto".
/// On Fv all three can, in any combination, and what is not on Auto is locked.
extension CameraStatus {
    public static let exposure: [CameraSetting] = [.shutterSpeed, .aperture, .iso]

    /// Whether the camera chooses this itself now, in its shooting mode or because it is set to Auto.
    public func isAutomatic(_ setting: CameraSetting) -> Bool {
        guard Self.exposure.contains(setting), let value = values[setting], value.name != "Bulb" else { return false }
        // In manual exposure a setting without choices is one that cannot be changed, such as a lens without contacts.
        return value.isAuto || (values[.mode]?.name != "M" && choices[setting]?.isEmpty != false)
    }

    /// Whether nothing is left to the camera, so that compensation has no effect.
    public var isManual: Bool {
        ["M", "Fv"].contains(values[.mode]?.name) && !Self.exposure.contains(where: isAutomatic)
    }

    /// Whether compensation changes a photo now: wherever the camera chooses, which is also M with the ISO on Auto. On Fv it
    /// always does, because each of the three values can be handed back at any moment.
    public var usesCompensation: Bool {
        switch values[.mode]?.name {
        case "P", "Tv", "Av", "Fv": true
        case "M": Self.exposure.contains(where: isAutomatic)
        case nil, "Bulb": false
        // A full automatic mode takes none, and the camera's own modes are as their owner has made them.
        default: Self.exposure.contains(where: isAutomatic) && choices[.exposureCompensation]?.isEmpty == false
        }
    }

    /// Whether everything is set by hand, so that the camera would keep a compensation and do nothing with it.
    public var ignoresCompensation: Bool { ["M", "Bulb"].contains(values[.mode]?.name) && !usesCompensation }

    /// Whether turning the dial of a setting does anything.
    public func canTurn(_ setting: CameraSetting) -> Bool {
        choices[setting]?.isEmpty == false && !(setting == .exposureCompensation && ignoresCompensation)
    }

    /// Whether the photographer can hand this one setting to the camera and take it back.
    public func canBeAuto(_ setting: CameraSetting) -> Bool {
        Self.exposure.contains(setting) && choices[setting]?.contains(where: \.isAuto) == true
    }

    /// What a photo would be taken with. Without a word from the meter, a camera that has one says "Auto",
    /// because the value that was last set by hand would be wrong.
    public func inUse(_ setting: CameraSetting) -> SettingValue? {
        guard isAutomatic(setting) else { return values[setting] }
        return metered[setting]?.value ?? (abilities.contains(.meter) ? .auto : values[setting])
    }

    /// The values to turn through. Auto is not between two of them, so it has a switch of its own.
    public func scale(of setting: CameraSetting) -> [SettingValue] {
        let offered = choices[setting] ?? []
        // Without choices only the camera turns this one, and its dial still shows where it stands.
        if offered.isEmpty, isAutomatic(setting) { return metered[setting]?.scale ?? [] }
        return Self.exposure.contains(setting) ? offered.filter { !$0.isAuto } : offered
    }

    /// Where a value is on the scale. Auto is where the camera's own choice is, so that turning goes on from there.
    public func place(of value: SettingValue?, on setting: CameraSetting) -> Int? {
        let scale = scale(of: setting)
        guard let value, !scale.isEmpty else { return nil }
        guard value.isAuto, Self.exposure.contains(setting) else {
            // The meter counts more finely than the values that can be set.
            return scale.firstIndex(of: value) ?? (isAutomatic(setting) ? scale.closest(to: value, in: setting).flatMap(scale.firstIndex) : nil)
        }
        let start = metered[setting]?.value ?? [.shutterSpeed: SettingValue("1/125", amount: 1 / 125), .aperture: SettingValue("f/5.6", amount: 5.6)][setting]
        return start.flatMap { scale.closest(to: $0, in: setting) }.flatMap(scale.firstIndex) ?? 0
    }

    /// Where the camera can go no further with a value it chooses itself.
    public func end(of setting: CameraSetting) -> LightEnd? {
        guard isAutomatic(setting), let metered = metered[setting], metered.scale.count > 1 else { return nil }
        return metered.value == metered.scale.first ? .most : metered.value == metered.scale.last ? .least : nil
    }

    /// Set when everything left to the camera has reached the same end, so that a photo can come out too dark or too bright.
    /// Not if one of them is still unknown, such as the ISO of a camera that does not report it.
    public var lightLimit: LightEnd? {
        let ends = Self.exposure.filter(isAutomatic).map(end)
        guard let first = ends.first, let first else { return nil }
        return ends.allSatisfy { $0 == first } ? first : nil
    }

    /// Whether the camera chooses something and does not say what now.
    public var isUnmeasured: Bool {
        abilities.contains(.meter) && Self.exposure.contains { isAutomatic($0) && $0 != .iso && metered[$0]?.isLive != true }
    }

    /// The value for the Delete key, as on the camera's own body: Auto, or no compensation.
    public func resetValue(of setting: CameraSetting) -> SettingValue? {
        if canBeAuto(setting) { return .auto }
        return setting == .exposureCompensation ? choices[setting]?.first { $0.amount == 0 } : nil
    }
}

/// The two ends of what a camera can choose from.
public enum LightEnd: Sendable {
    /// Widest or slowest. With still less light, a photo gets too dark.
    case most
    /// Smallest or fastest. With still more light, a photo gets too bright.
    case least
}

extension SettingValue {
    public static let auto = SettingValue("Auto")
    public var isAuto: Bool { self == .auto }
}
