import Cameras
import Foundation

/// Canon's codes in the words that all cameras share.
extension CameraSession {
    static let properties: [CameraSetting: CanonProperty] = [
        .mode: .exposureMode, .shutterSpeed: .shutterSpeed, .aperture: .aperture, .iso: .iso,
        .exposureCompensation: .exposureCompensation, .whiteBalance: .whiteBalance, .kelvin: .kelvin, .quality: .quality,
        .metering: .metering, .drive: .drive, .pictureStyle: .pictureStyle, .focusMode: .focusMode, .focusArea: .focusArea,
    ]

    public var status: CameraStatus {
        if let translated { return translated }
        var status = CameraStatus()
        for (setting, property) in Self.properties {
            status.values[setting] = state.values[property].map { CanonValue.value($0, of: property) }
            guard var offered = state.choices[property] ?? (property == .exposureMode ? [] : nil) else { continue }
            if property == .exposureMode { offered = CanonProperty.shootingModes(offered: offered, camera: info.model) }
            status.choices[setting] = offered.map { CanonValue.value($0, of: property) }
        }
        for (setting, property) in Self.properties {
            guard let reading = state.readings[property], let value = CanonValue.metered(reading.code, of: property) else { continue }
            status.metered[setting] = CameraStatus.Metered(value: value, isLive: reading.isLit)
        }
        status.photosLeft = state.values[.availableShots].map(Int.init)
        status.battery = state.values[.battery].flatMap { [0: 10, 1: 50, 2: 100, 4: 75, 5: 25][$0] }
        status.shutterCount = state.shutterCount
        let operations = info.operations
        if operations.isEmpty || operations.contains(CanonOperation.zoom) { status.abilities.insert(.zoom) }
        if sensor != nil, operations.contains(CanonOperation.focus) { status.abilities.insert(.focusPoint) }
        if operations.contains(CanonOperation.moveFocus) { status.abilities.insert(.focusSteps) }
        if operations.contains(CanonOperation.reportDisplay) { status.abilities.insert(.meter) }
        if operations.contains(CanonOperation.startBulb) { status.abilities.insert(.bulb) }
        if operations.contains(CanonOperation.movieModeOn) { status.abilities.insert(.movie) }
        status.isRecording = state.values[.recording] == 4
        // Only EOS R bodies can be asked safely. Others give the count when they connect, or not at all.
        if info.model.contains("EOS R") { status.abilities.insert(.shutterCount) }
        translated = status
        return status
    }

    public func set(_ setting: CameraSetting, to value: SettingValue) async throws {
        guard let property = Self.properties[setting],
              let code = CanonValue.code(for: value, of: property, offered: state.choices[property] ?? []) else {
            throw CameraError.notSupported
        }
        try await set(property, to: code)
    }

    public nonisolated func shotsTaken(inPhoto data: Data) -> UInt32? { ShutterCount.total(inPhoto: data) }

    public var notes: [String] {
        ["Connecting: " + openSteps.map { "\($0.name) \(Int($0.duration / .milliseconds(1))) ms" }.joined(separator: ", "),
         "Last shot: \(lastShot.isEmpty ? "none" : lastShot), focus mode \(state.values[.focusMode].map(String.init) ?? "not given")",
         "Display: version \(state.values[.displayVersion].map { String($0, radix: 16) } ?? "not given"), last report "
             + (lastDisplay.isEmpty ? "none" : lastDisplay.map { String(format: "%02x", $0) }.joined(separator: " ")),
         "Model: \(info.model.isEmpty ? "not given" : info.model), \(info.operations.count) operations"]
    }

    /// The size of a full photo, which is also what the camera counts focus places in.
    var sensor: CGSize? {
        // The longest name first, so that "R5" does not stand for every R5.
        Self.sensors.filter { info.model.hasSuffix($0.0) }.max { $0.0.count < $1.0.count }.map { CGSize(width: $0.1, height: $0.2) }
    }

    private static let sensors: [(String, Double, Double)] = [
        ("EOS R5", 8192, 5464), ("EOS R5 C", 8192, 5464), ("EOS R5m2", 8192, 5464), ("EOS R5 Mark II", 8192, 5464),
        ("EOS 5DS R", 8688, 5792), ("EOS 5DS", 8688, 5792), ("EOS R", 6720, 4480), ("EOS RP", 6240, 4160),
        ("EOS R3", 6000, 4000), ("EOS R6", 5472, 3648), ("EOS R6m2", 6000, 4000), ("EOS R7", 6960, 4640),
        ("EOS R8", 6000, 4000), ("EOS R10", 6000, 4000), ("EOS R50", 6000, 4000), ("EOS 5D Mark IV", 6720, 4480),
    ]
}
