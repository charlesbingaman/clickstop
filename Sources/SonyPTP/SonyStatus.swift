import Foundation

/// Sony's codes in the words that all cameras share.
extension SonySession {
    /// Where a setting is found. The first code that the camera has counts.
    static let settings: [CameraSetting: [SonyProperty]] = [
        .mode: [.mode], .shutterSpeed: [.shutterSpeed], .aperture: [.aperture], .iso: [.isoDirect, .iso],
        .exposureCompensation: [.exposureCompensationDirect, .exposureCompensation], .whiteBalance: [.whiteBalance], .kelvin: [.kelvin],
        .metering: [.metering], .drive: [.drive], .focusMode: [.focusMode], .focusArea: [.focusArea], .aspectRatio: [.aspectRatio],
        .autoLighting: [.dynamicRange], .shutterType: [.shutterType], .silentShutter: [.silentShutter],
    ]

    func property(for setting: CameraSetting) -> SonyProperty? {
        guard let codes = Self.settings[setting] else { return nil }
        // The two extra numbers mean this only on newer bodies.
        if speaks == .values, let direct = codes.first(where: { entries[$0.rawValue] != nil }) { return direct }
        return codes.last
    }

    public var status: CameraStatus {
        if let translated { return translated }
        var status = CameraStatus()
        for setting in Self.settings.keys {
            guard let property = property(for: setting), let entry = entries[property.rawValue] else { continue }
            status.values[setting] = SonyValue.value(entry.value, of: property)
            var choices: [SettingValue] = []
            for value in offered(property, entry).compactMap({ SonyValue.value($0, of: property) }) where !choices.contains(value) { choices.append(value) }
            status.choices[setting] = choices
        }
        if let quality {
            status.values[.quality] = SettingValue(quality.name)
            status.choices[.quality] = qualities.map { SettingValue($0.name) }
        }
        // Bulb is a shutter speed on a Sony, and a mode for the app.
        if status.values[.mode]?.name == "M", status.values[.shutterSpeed]?.name == "Bulb" { status.values[.mode] = SettingValue("Bulb") }
        // What the camera chooses itself is reported like any other value, and always up to date.
        let chosen: [CameraSetting] = switch status.values[.mode]?.name {
        case "Av": [.shutterSpeed]
        case "Tv": [.aperture]
        case "M", "Bulb", nil: []
        default: [.shutterSpeed, .aperture]
        }
        for setting in chosen {
            guard let value = status.values[setting], value.amount != nil, let property = property(for: setting) else { continue }
            let scale = property == .aperture ? SonyValue.apertures : SonyValue.shutterSpeeds
            status.metered[setting] = .init(value: value, isLive: true, scale: scale.compactMap { SonyValue.value($0, of: property) })
        }
        status.battery = value(.battery).flatMap { $0 >= 0 ? Int($0) : nil }
        status.photosLeft = isOnCardToo ? value(.shotsLeft).map(Int.init) : nil
        status.isRecording = value(.recording) == 1
        status.keepsPhotosOnCard = isOnCardToo
        status.movesLensOnManual = true
        status.abilities = [.meter]
        if abilities.has(.oneShot) { status.abilities.insert(.bulb) }
        if abilities.has(.recordMovie) { status.abilities.insert(.movie) }
        if abilities.has(.moveFocus) { status.abilities.insert(.focusSteps) }
        if abilities.has(.zoomLens) { status.abilities.insert(.powerZoom) }
        if abilities.has(.focusPoint) { status.abilities.insert(.focusPoint) }
        translated = status
        return status
    }

    /// What the computer may choose now.
    private func offered(_ property: SonyProperty, _ entry: SonyEntry) -> [Int64] {
        switch entry.state {
        case .off: guard rests(property) else { return [] }
        case .shown:
            // Older bodies call these two "display only" and take them all the same.
            guard speaks == .steps, property == .focusMode || property == .metering else { return [] }
        case .on: break
        }
        switch property {
        case .mode: return SonyValue.modesToOffer.compactMap { mode in entry.choices.first { $0 & 0xFFFF == mode } }
        case .kelvin:
            guard let range = entry.range, range.step > 0, range.high > range.low, (range.high - range.low) / range.step < 1000 else { return entry.choices }
            return Array(stride(from: range.low, through: range.high, by: Int(range.step)))
        case .iso, .isoDirect:
            // Several photos in one, against noise, is no ISO of its own.
            return (dials[property]?.values ?? entry.choices).filter { $0 >> 24 == 0 }
        case .shutterSpeed:
            guard let dial = dials[property] else { return entry.choices }
            return value(.mode) == 1 ? dial.values : dial.values.filter { $0 != SonyValue.bulb }
        default:
            if let dial = dials[property] { return dial.values }
            // Values without a name mean nothing to anyone.
            var named = entry.choices.filter { SonyValue.isNamed($0, of: property) || $0 == entry.value }
            // Listed by an A5100, which does not take it.
            if property == .focusMode, speaks == .steps, entry.value != 0x8007 { named.removeAll { $0 == 0x8007 } }
            // Two of the exposure lists come from the highest value down.
            return property == .exposureCompensationDirect || property == .exposureCompensation ? named.sorted() : named
        }
    }

    // MARK: RAW and JPEG

    var quality: SonyQuality? {
        let size = value(.imageSize) ?? 1
        if let format = value(.fileFormat) { return SonyQuality(format: format, jpegQuality: value(.jpegQuality) ?? 2, size: size) }
        return value(.compression).map { SonyQuality(compression: $0, size: size) }
    }

    /// Every pair that the camera can write.
    private var qualities: [SonyQuality] {
        let sizes = entry(.imageSize)?.choices.filter { (1...3).contains($0) } ?? [1]
        var found: [SonyQuality] = []
        if let formats = entry(.fileFormat) {
            guard formats.state == .on else { return [] }
            let levels = entry(.jpegQuality)?.choices.filter { (1...4).contains($0) } ?? [2]
            for format in formats.choices.filter({ (1...3).contains($0) }) {
                for level in levels { for size in sizes { found.append(SonyQuality(format: format, jpegQuality: level, size: size)) } }
            }
        } else {
            guard let levels = entry(.compression), levels.state == .on || rests(.compression) else { return [] }
            // An A5100 lists 0x20 and 0x23 as well, which nobody has explained yet.
            for level in levels.choices.sorted(by: >) where level < 0x20 {
                // With a RAW, an older body always writes the large JPEG.
                for size in level & 0x10 != 0 ? [1] : sizes { found.append(SonyQuality(compression: level, size: size)) }
            }
        }
        return found.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func set(_ quality: SonyQuality) async throws {
        // The size first, while the camera still lets it be changed, and again once a JPEG is on.
        func setSize() async throws {
            if quality.jpeg != nil, value(.imageSize) != nil, value(.imageSize) != quality.size, entry(.imageSize)?.state == .on { try await write(.imageSize, quality.size) }
        }
        if value(.fileFormat) != nil {
            try await write(.fileFormat, quality.format)
            if quality.jpeg != nil, value(.jpegQuality) != nil { try await write(.jpegQuality, quality.jpegQuality) }
        } else {
            try await write(.compression, quality.compression)
        }
        try await setSize()
    }

    // MARK: Changing

    public func set(_ setting: CameraSetting, to value: SettingValue) async throws {
        if setting == .quality {
            guard let quality = qualities.first(where: { $0.name == value.name }) else { throw CameraError.notSupported }
            return try await set(quality)
        }
        if setting == .mode { return try await setMode(value) }
        guard let property = property(for: setting), let entry = entry(property) else { throw CameraError.notSupported }
        let known = [entry.value] + (dials[property]?.scale ?? entry.choices) + (setting == .kelvin ? offered(property, entry) : [])
        guard let code = known.first(where: { SonyValue.value($0, of: property) == value }) else { throw CameraError.notTaken(setting, value) }
        try await give(property, code)
    }

    private func give(_ property: SonyProperty, _ code: Int64) async throws {
        if speaks == .steps, dials[property] != nil {
            // Some of these bodies have a second number for the shutter speed that takes it as it is.
            if property == .shutterSpeed, entry(.shutterSpeedDirect)?.type == entry(property)?.type, entry(.shutterSpeedDirect)?.state == .on {
                return try await write(.shutterSpeedDirect, code)
            }
            return try await turn(property, to: code)
        }
        try await write(property, code)
    }

    private func setMode(_ mode: SettingValue) async throws {
        guard let entry = entry(.mode) else { throw CameraError.notSupported }
        let isBulb = mode.name == "Bulb", name = isBulb ? "M" : mode.name
        if SonyValue.value(entry.value, of: .mode)?.name != name {
            guard let code = offered(.mode, entry).first(where: { SonyValue.value($0, of: .mode)?.name == name }) else { throw CameraError.notTaken(.mode, mode) }
            try await write(.mode, code)
            guard value(.mode) == code else { throw CameraError.notTaken(.mode, mode) }
        }
        guard name == "M" else { return }
        if isBulb {
            if value(.shutterSpeed) != SonyValue.bulb { speedBeforeBulb = value(.shutterSpeed) }
            try await give(.shutterSpeed, SonyValue.bulb)
        } else if value(.shutterSpeed) == SonyValue.bulb {
            try await give(.shutterSpeed, speedBeforeBulb ?? 1 << 16 | 60)
        }
    }

    // MARK: The report

    public var notes: [String] {
        let known = Set(SonyProperty.allCases.map(\.rawValue))
        func hex(_ code: some BinaryInteger) -> String { String(code, radix: 16) }
        return [
            "Connecting: " + openSteps.map { "\($0.name) \(Int($0.duration / .milliseconds(1))) ms" }.joined(separator: ", "),
            "Model: \(info.model.isEmpty ? "not given" : info.model), Sony protocol \(hex(abilities.version)), \(info.operations.count) operations",
            "Last shot: \(lastShot.isEmpty ? "none" : lastShot), focus mode \(value(.focusMode).map(hex) ?? "not given")",
            "Photos fetched: " + (fetches.isEmpty ? "none" : fetches.joined(separator: ", ")),
            "Photos go to: \(value(.destination).map(hex) ?? "the computer, as the camera does not say")",
            "Dials turned: " + (turnNotes.isEmpty ? "none" : turnNotes.joined(separator: ", ")),
            "Live view: " + (liveViewNote.isEmpty ? "none" : liveViewNote),
            "Without a name: " + (nameless.isEmpty ? "none" : nameless.joined(separator: ", ")),
            "Not used by this app: " + reportOrder.filter { !known.contains($0) }.map { "\(hex($0))=\(hex(entries[$0]?.value ?? 0))" }.joined(separator: " "),
            "Controls: " + abilities.controls.sorted().map(hex).joined(separator: " "),
        ]
    }

    /// Values this camera has that are shown as a number.
    private var nameless: [String] {
        SonyProperty.allCases.compactMap { property in
            guard let entry = entries[property.rawValue] else { return nil }
            let unknown = Set(entry.choices + [entry.value]).filter { !SonyValue.isNamed($0, of: property) }.sorted()
            return unknown.isEmpty ? nil : "\(property) " + unknown.map { String($0, radix: 16) }.joined(separator: " ")
        }
    }
}

// MARK: The memory card

/// On PC Remote the camera shows its memory card to nobody: that needs its other USB modes. Asking all the same can hang it.
extension SonySession {
    public nonisolated var width: Int { 1 }
    public nonisolated var chunkSize: Int { 1 << 20 }
    public nonisolated var isFast: Bool { false }

    public func contents() async throws -> CardContents { throw CameraError.cardHidden }
    public func bytes(of file: CardFile, from offset: Int, count: Int) async throws -> Data { throw CameraError.cardHidden }
}
