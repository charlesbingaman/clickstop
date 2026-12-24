/// The camera settings under the names that shortcuts keep, so they must not change. They are those of `CameraSetting`.
public enum SettingName: String, CaseIterable, Sendable {
    case mode, shutterSpeed, aperture, iso, exposureCompensation
    case whiteBalance, kelvin
    case quality, metering, drive, pictureStyle
    case focusMode, focusArea
    case colorSpace, aspectRatio, noiseReduction, autoLighting
    case shutterType, silentShutter, continuousFocus

    /// What most cameras offer, for a shortcut that is made without one.
    public var usual: [String] {
        switch self {
        case .mode: ["M", "Fv", "Av", "Tv", "P"]
        case .shutterSpeed: ["Auto", "30\"", "15\"", "8\"", "4\"", "2\"", "1\"", "0.5\"", "1/4", "1/8", "1/15", "1/30", "1/60", "1/125", "1/250", "1/500", "1/1000", "1/2000", "1/4000", "1/8000"]
        case .aperture: ["Auto", "f/1.4", "f/2", "f/2.8", "f/4", "f/5.6", "f/8", "f/11", "f/16", "f/22"]
        case .iso: ["Auto", "100", "200", "400", "800", "1600", "3200", "6400", "12800"]
        case .exposureCompensation: ["-3.0", "-2.0", "-1.0", "0", "+1.0", "+2.0", "+3.0"]
        case .whiteBalance: ["Auto", "Daylight", "Shade", "Cloudy", "Tungsten", "Flash", "Kelvin"]
        case .kelvin: ["2800 K", "3200 K", "4000 K", "5000 K", "5200 K", "5600 K", "6500 K", "8000 K"]
        case .quality: ["RAW", "cRAW", "RAW + Large Fine", "Large Fine JPEG"]
        case .focusMode: ["One Shot", "Servo", "AI Focus"]
        default: []
        }
    }
}
