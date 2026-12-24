import Cameras
import Foundation

/// Canon's codes in the words that all cameras share.
extension CameraSession {
    static let properties: [CameraSetting: CanonProperty] = [
        .mode: .exposureMode, .shutterSpeed: .shutterSpeed, .aperture: .aperture, .iso: .iso,
        .exposureCompensation: .exposureCompensation, .whiteBalance: .whiteBalance, .kelvin: .kelvin, .quality: .quality,
        .metering: .metering, .drive: .drive, .pictureStyle: .pictureStyle, .focusMode: .focusMode, .focusArea: .focusArea,
        .colorSpace: .colorSpace, .aspectRatio: .aspectRatio, .noiseReduction: .noiseReduction, .autoLighting: .autoLighting,
        .shutterType: .shutterType, .silentShutter: .silentShutter, .continuousFocus: .continuousFocus,
        .reviewTime: .reviewTime, .autoPowerOff: .autoPowerOff,
    ]

    public var status: CameraStatus {
        if let translated { return translated }
        var status = CameraStatus()
        for (setting, property) in Self.properties {
            status.values[setting] = state.values[property].map { CanonValue.value($0, of: property) }
            guard var offered = state.choices[property] ?? (property == .exposureMode ? [] : nil) else { continue }
            if property == .exposureMode { offered = CanonProperty.shootingModes(offered: offered, camera: info.model) }
            var choices: [SettingValue] = []
            for value in offered.map({ CanonValue.value($0, of: property) }) where !choices.contains(value) { choices.append(value) }
            status.choices[setting] = choices
        }
        // On Fv each of the three can be handed back to the camera, also if its list does not say so.
        if status.values[.mode]?.name == "Fv" {
            for setting in CameraStatus.exposure {
                guard let property = Self.properties[setting] else { continue }
                let offered = state.choices[property] ?? [], auto = CanonValue.autoCode(of: property, offered: offered)
                if state.values[property] == auto { status.values[setting] = .auto }
                guard !offered.isEmpty else { continue }
                let own = CanonValue.value(auto, of: property)
                status.choices[setting] = [.auto] + (status.choices[setting] ?? []).filter { !$0.isAuto && $0 != own }
            }
        }
        for (setting, property) in Self.properties {
            guard let reading = state.readings[property], let value = CanonValue.metered(reading.code, of: property) else { continue }
            status.metered[setting] = CameraStatus.Metered(value: value, isLive: reading.isLit, scale: CanonValue.scale(between: reading.ends, of: property))
        }
        status.photosLeft = state.values[.availableShots].map(Int.init)
        status.battery = state.values[.battery].flatMap { [0: 10, 1: 50, 2: 100, 4: 75, 5: 25][$0] }
        status.shutterCount = state.shutterCount
        let operations = info.operations
        if operations.isEmpty || operations.contains(CanonOperation.zoom) { status.abilities.insert(.zoom) }
        if sensor != nil, operations.contains(CanonOperation.focus) { status.abilities.insert(.focusPoint) }
        if operations.contains(CanonOperation.moveFocus) { status.abilities.insert(.focusSteps) }
        if operations.contains(CanonOperation.reportDisplay) { status.abilities.insert(.meter) }
        if operations.contains(CanonOperation.startBulb) || operations.contains(CanonOperation.releaseOn) { status.abilities.insert(.bulb) }
        if operations.contains(CanonOperation.movieModeOn) { status.abilities.insert(.movie) }
        if state.values[.depthPreview] != nil || operations.contains(CanonOperation.depthPreview) { status.abilities.insert(.depthPreview) }
        status.isRecording = state.values[.recording] == 4
        // Only EOS R bodies can be asked safely. Others give the count when they connect, or not at all.
        if info.model.contains("EOS R") { status.abilities.insert(.shutterCount) }
        translated = status
        return status
    }

    public func set(_ setting: CameraSetting, to value: SettingValue) async throws {
        guard let property = Self.properties[setting],
              let code = value.isAuto && CameraStatus.exposure.contains(setting) && status.values[.mode]?.name == "Fv"
                  ? CanonValue.autoCode(of: property, offered: state.choices[property] ?? [])
                  : CanonValue.code(for: value, of: property, offered: state.choices[property] ?? []) else {
            throw CameraError.notSupported
        }
        try await set(property, to: code)
    }

    public nonisolated func shotsTaken(inPhoto data: Data) -> UInt32? { ShutterCount.total(inPhoto: data) }

    public var notes: [String] {
        ["Connecting: " + openSteps.map { "\($0.name) \(Int($0.duration / .milliseconds(1))) ms" }.joined(separator: ", "),
         "Long exposures: \(info.operations.contains(CanonOperation.startBulb) ? "by command" : "by holding the button")",
         "Last shot: \(lastShot.isEmpty ? "none" : lastShot), focus mode \(state.values[.focusMode].map(String.init) ?? "not given")",
         "Meter: \(measures.isEmpty ? "not woken" : measures.suffix(8).joined(separator: ", "))",
         "Display: version \(state.values[.displayVersion].map { String($0, radix: 16) } ?? "not given"), last report "
             + (lastDisplay.isEmpty ? "none" : Self.hex(lastDisplay)),
         "Displays: " + (displays.isEmpty ? "none" : displays.map { (time: Duration, body: Data) -> String in
             String(format: "%.2f s ", time / .seconds(1)) + Self.hex(body.dropFirst(8))
         }.joined(separator: ", ")),
         "Live view: " + (lastLiveView.isEmpty ? "none" : LiveView.parts(of: lastLiveView).map { part in
             "\(part.type) (\(part.body.count)) " + Self.hex(part.body.prefix(48))
         }.joined(separator: ", ")),
         "Level: " + levels.description,
         "Files: " + (announced.suffix(4).map { "\($0.fileName) \(String($0.handle, radix: 16))" }
             + repeats.suffix(4).map { "again \($0.fileName) \(String($0.handle, radix: 16))" }).joined(separator: ", "),
         "Codes: " + [CanonProperty.exposureMode, .shutterSpeed, .aperture, .iso, .shutterType, .autoLighting, .aspectRatio].map { property in
             let hex = { (code: UInt32) in String(code, radix: 16) }
             return "\(property) \(state.values[property].map(hex) ?? "none") of [\((state.choices[property] ?? []).map(hex).joined(separator: " "))]"
         }.joined(separator: ", "),
         "Without a name: " + (nameless.isEmpty ? "none" : nameless.joined(separator: ", ")),
         "Model: \(info.model.isEmpty ? "not given" : info.model), \(info.operations.count) operations"]
    }

    private static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined(separator: " ") }

    /// Values this camera has that are shown as a number, for the report.
    var nameless: [String] {
        Self.properties.values.compactMap { property -> String? in
            // The list of modes names many that the app leaves out.
            let offered = property == .exposureMode ? [] : state.choices[property] ?? []
            let codes = Set(offered + (state.values[property].map { [$0] } ?? []))
            let unknown = codes.filter { !CanonValue.isNamed($0, of: property) }.sorted()
            guard !unknown.isEmpty else { return nil }
            return "\(property) " + unknown.map { String($0, radix: 16) }.joined(separator: " ")
        }.sorted()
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
