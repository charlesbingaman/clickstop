import Foundation

/// Gives a camera the settings that were saved from it or from another one.
public enum CameraRecall {
    /// The mode decides what else can be set, and the white balance whether a temperature can.
    /// How long the camera stays awake and shows a photo on its own screen is no part of a look, so it is left out.
    static let order: [CameraSetting] = [
        .mode, .drive, .quality, .aspectRatio, .colorSpace, .noiseReduction, .autoLighting, .shutterType, .silentShutter,
        .metering, .pictureStyle, .focusMode, .focusArea, .continuousFocus, .whiteBalance, .kelvin,
        .iso, .aperture, .shutterSpeed, .exposureCompensation,
    ]

    /// What is worth saving: only what the computer may set now.
    public static func values(of status: CameraStatus) -> [CameraSetting: SettingValue] {
        status.values.filter { setting, value in
            guard order.contains(setting) else { return false }
            // A temperature that is not in use would only confuse later.
            if setting == .kelvin, status.values[.whiteBalance]?.name != "Kelvin" { return false }
            return status.choices[setting]?.contains(value) == true
        }
    }

    /// Goes on when the camera refuses one setting.
    /// - Returns: the settings that could not be given, or only roughly.
    public static func apply(_ saved: [CameraSetting: SettingValue], to camera: any RemoteCamera) async throws -> [CameraSetting] {
        var missed: [CameraSetting] = []
        for setting in order {
            guard let wanted = saved[setting] else { continue }
            try Task.checkCancellation()
            let status = await camera.status
            if status.values[setting] == wanted { continue }
            guard let nearest = (status.choices[setting] ?? []).closest(to: wanted, in: setting) else {
                missed.append(setting)
                continue
            }
            do {
                try await camera.setAndWait(setting, to: nearest)
                if nearest != wanted { missed.append(setting) }
            } catch where !CameraError.isLinkLost(error) && !(error is CancellationError) {
                missed.append(setting)
            }
        }
        return missed
    }
}
