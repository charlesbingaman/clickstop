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
        return Self.exposure.contains(setting) ? offered.filter { !$0.isAuto } : offered
    }

    /// Where a value is on the scale. Auto is where the camera's own choice is, so that turning goes on from there.
    public func place(of value: SettingValue?, on setting: CameraSetting) -> Int? {
        let scale = scale(of: setting)
        guard let value, !scale.isEmpty else { return nil }
        guard value.isAuto, Self.exposure.contains(setting) else { return scale.firstIndex(of: value) }
        let start = metered[setting]?.value ?? [.shutterSpeed: SettingValue("1/125", amount: 1 / 125), .aperture: SettingValue("f/5.6", amount: 5.6)][setting]
        return start.flatMap { scale.closest(to: $0, in: setting) }.flatMap(scale.firstIndex) ?? 0
    }

    /// The value for the Delete key, as on the camera's own body: Auto, or no compensation.
    public func resetValue(of setting: CameraSetting) -> SettingValue? {
        if canBeAuto(setting) { return .auto }
        return setting == .exposureCompensation ? choices[setting]?.first { $0.amount == 0 } : nil
    }
}

extension SettingValue {
    public static let auto = SettingValue("Auto")
    public var isAuto: Bool { self == .auto }
}
