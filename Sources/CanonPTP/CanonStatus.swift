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
            if property == .exposureMode {
                offered = CanonProperty.shootingModes(offered: overrulesDial ? state.choices[.modeDial] ?? [] : offered, camera: info.model)
            }
            // Some bodies list an ISO that nobody has a name for. It still shows if the camera is set to it.
            if [.shutterSpeed, .aperture, .iso].contains(property) { offered.removeAll { !CanonValue.isNamed($0, of: property) } }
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
        if operations.contains(CanonOperation.startBulb) || operations.contains(CanonOperation.releaseOn) && !isCompact { status.abilities.insert(.bulb) }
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
                  : CanonValue.code(for: value, of: property, offered: state.choices[setting == .mode && overrulesDial ? .modeDial : property] ?? []) else {
            throw CameraError.notSupported
        }
        guard setting == .mode, overrulesDial else { return try await set(property, to: code) }
        isDialOverruled = true
        try await run(CanonOperation.overruleDial, [1], busyRetries: 5)
        try await set(.modeDial, to: code)
    }

    /// Whether the mode is changed in place of the camera's dial. The R5 has no dial, and takes the mode itself.
    var overrulesDial: Bool {
        !info.model.contains("EOS R5") && info.operations.contains(CanonOperation.overruleDial) && state.choices[.modeDial]?.isEmpty == false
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
    var sensor: CGSize? { CameraModel.canon(info.model).map { CGSize(width: $0.width, height: $0.height) } }
}
