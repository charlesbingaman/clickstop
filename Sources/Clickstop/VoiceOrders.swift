import Assist
import Cameras
import Shoots
import SwiftUI
import Words

/// What came of one spoken sentence.
struct VoiceReport: Equatable {
    /// In the order in which it was said, for the screen: "Aperture f/2.8".
    var done: [String] = []
    /// The same for the ear, which needs less: "f/2.8".
    var spoken: [String] = []
    /// What could not be done, and why.
    var problems: [String] = []
    /// Whether everyone sees or hears by itself that it was done, such as a photo or another picture on screen.
    var isObvious = true

    mutating func add(_ words: String, spoken: String? = nil) {
        done.append(words)
        if let spoken { (self.spoken, isObvious) = (self.spoken + [spoken], false) }
    }
}

/// Carries out one spoken sentence, part by part. A part that cannot be done is told, and the others are done all the same.
@MainActor
struct VoiceOrders {
    let model: ShootingModel
    let voice: VoiceControl

    private struct Refusal: LocalizedError {
        let errorDescription: String?
        init(_ words: String) { errorDescription = words }
    }

    func carryOut(_ commands: [SpokenCommand]) async -> VoiceReport {
        var report = VoiceReport(), rest = commands[...], photos = 0
        while let command = rest.first, !Task.isCancelled {
            let settings = rest.prefix { $0.isSetting }
            if !settings.isEmpty {
                rest = rest.dropFirst(settings.count)
                await turn(Array(settings), &report)
                continue
            }
            rest = rest.dropFirst()
            do {
                if command == .shoot {
                    try await shoot(waits: !rest.isEmpty)
                    photos += 1
                    if rest.first != .shoot {
                        report.add(photos == 1 ? loc("Photo") : loc("\(photos) photos"))
                        photos = 0
                    }
                } else { try await obey(command, waits: !rest.isEmpty, &report) }
            } catch {
                if photos > 0 { report.add(photos == 1 ? loc("Photo") : loc("\(photos) photos")) }
                photos = 0
                report.problems.append(error.localizedDescription)
                // The other nine photos would fail in the same way.
                if command == .shoot { rest = rest.drop { $0 == .shoot } }
            }
        }
        return report
    }

    // MARK: Photos

    private func shoot(waits: Bool) async throws {
        guard model.isConnected else { throw Refusal(loc("No camera is connected")) }
        // The camera is still busy with the photo before.
        try await until(60) { !model.isShooting || !model.isConnected }
        if model.series.isRunning { throw Refusal(loc("A series is running")) }
        if model.camera.isRecording { throw Refusal(loc("The camera is recording a movie")) }
        guard model.series.plan.isJustOnePhoto else {
            model.startSeries(autofocus: nil)
            guard model.series.isRunning else { throw Refusal(model.problem ?? loc("The series did not start")) }
            if waits { try await until(600) { !model.series.isRunning } }
            return
        }
        guard let shot = model.takePhoto() else { throw Refusal(loc("The camera is busy")) }
        if let fault = await shot.value { throw Refusal(loc("No photo was taken. \(fault.localizedDescription)")) }
    }

    /// Waits without holding anything up. Throws if "stop" was said meanwhile.
    private func until(_ seconds: Double, _ isDone: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !isDone(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
    }

    // MARK: Settings

    /// Turns everything that was said in one go, and waits until the camera confirms it.
    private func turn(_ commands: [SpokenCommand], _ report: inout VoiceReport) async {
        guard model.isConnected else { return report.problems.append(loc("No camera is connected")) }
        var before: [CameraSetting: SettingValue] = [:], sent: [(setting: CameraSetting, value: SettingValue)] = []
        func send(_ setting: CameraSetting, _ value: SettingValue) {
            if before[setting] == nil { before[setting] = model.value(of: setting) }
            model.set(setting, to: value)
            sent.removeAll { $0.setting == setting }
            sent.append((setting, value))
        }
        // The mode decides what can be set at all, and the white balance whether kelvin count.
        let first = commands.filter { if case .change(.mode, _) = $0 { true } else { false } }, others = commands.filter { !first.contains($0) }
        for command in first + others {
            do {
                switch command {
                case .change(let setting, let text):
                    if setting == .kelvin { try await useKelvin(send) }
                    send(setting, try value(text, of: setting))
                    if setting == .mode { await confirm(sent) }
                case .stops(let setting, let stops):
                    let (setting, value) = try model.brighter(setting, by: stops, manually: voice.choices.stops)
                    send(setting, value)
                case .warmth(let more):
                    let now = kelvin
                    try await useKelvin(send)
                    guard let start = now ?? model.value(of: .kelvin)?.amount, let value = model.camera.choices[.kelvin]?.closest(to: SettingValue("", amount: start + more), in: .kelvin) else { throw Refusal(loc("This camera has no kelvin to turn")) }
                    send(.kelvin, value)
                default: break
                }
            } catch { report.problems.append(error.localizedDescription) }
        }
        await confirm(sent)
        guard !Task.isCancelled else { return }
        for (setting, value) in sent {
            let isKelvin = setting == .whiteBalance && sent.contains { $0.setting == .kelvin }
            if model.camera.values[setting] == value || model.value(of: setting) == value {
                if !isKelvin { report.add("\(setting.title) \(value.title)", spoken: Self.spoken(value, of: setting)) }
            } else {
                report.problems.append(loc("The camera did not take \(setting.words) \(value.title)"))
            }
        }
        voice.turned(before.filter { model.value(of: $0.key) != $0.value })
    }

    /// One value just as the camera offers it, chosen from a list.
    func set(_ setting: CameraSetting, to value: SettingValue) async -> VoiceReport {
        var report = VoiceReport()
        guard model.isConnected else {
            report.problems = [loc("No camera is connected")]
            return report
        }
        let before = model.value(of: setting)
        model.set(setting, to: value)
        await confirm([(setting, value)])
        if model.camera.values[setting] == value || model.value(of: setting) == value { report.add("\(setting.title) \(value.title)", spoken: Self.spoken(value, of: setting)) } else {
            report.problems.append(loc("The camera did not take \(setting.words) \(value.title)"))
        }
        if let before, before != value { voice.turned([setting: before]) }
        return report
    }

    /// What is known already to go wrong, before anything is done.
    func doubt(_ commands: [SpokenCommand]) -> (words: String, isRefusal: Bool)? {
        guard model.isConnected else { return nil }
        // Another mode has other values, and nobody knows them before the camera is in it.
        if commands.contains(where: { if case .change(.mode, _) = $0 { true } else { false } }) { return nil }
        var problems: [String] = []
        for command in commands {
            switch command {
            case _ where model.purchases.isBasic && command.needsPremium: problems.append(Premium.needed)
            // Kelvin come only with a white balance of their own, which is chosen on the way.
            case .change(let setting, let text) where setting != .kelvin:
                do { _ = try value(text, of: setting) } catch { problems.append(error.localizedDescription) }
            // After another change it would start somewhere else.
            case .stops(let setting, let stops) where commands.count == 1:
                do { _ = try model.brighter(setting, by: stops, manually: voice.choices.stops) } catch { problems.append(error.localizedDescription) }
            case .shoot, .focus: if model.series.isRunning { problems.append(loc("A series is running")) }
            case .act, .latest, .makeReference, .findFlaws: if shownDesk.items.isEmpty, !(command == .act(.zoom) && model.hasFrame) { problems.append(loc("No photos yet")) }
            case .undo: if voice.lastTurned.isEmpty, model.marks.undo?.canUndo != true { problems.append(loc("Nothing to undo")) }
            default: break
            }
        }
        if let first = problems.first { return (first, problems.count == commands.count) }
        // One word more than usual starts many photos.
        return commands.contains(.shoot) && !model.series.plan.isJustOnePhoto ? (loc("Starts the series that is set: \(model.series.summary)"), false) : nil
    }

    /// The camera answers with an event, or says no within half a second.
    private func confirm(_ sent: [(setting: CameraSetting, value: SettingValue)]) async {
        try? await until(3) { sent.allSatisfy { model.camera.values[$0.setting] == $0.value } || !model.isConnected }
    }

    private func useKelvin(_ send: (CameraSetting, SettingValue) -> Void) async throws {
        guard model.value(of: .whiteBalance)?.name != "Kelvin", let kelvin = model.camera.choices[.whiteBalance]?.first(where: { $0.name == "Kelvin" }) else { return }
        send(.whiteBalance, kelvin)
        try await until(3) { model.camera.values[.whiteBalance] == kelvin && model.camera.choices[.kelvin]?.isEmpty == false }
    }

    /// What the white balance is now, roughly, so that "warmer" starts there and not at some older value.
    private var kelvin: Double? {
        let name = model.value(of: .whiteBalance)?.name ?? ""
        return ["Daylight": 5200, "Shade": 7000, "Cloudy": 6000, "Tungsten": 3200, "Fluorescent": 4000, "Flash": 6000][name]
    }

    private func value(_ text: String, of setting: CameraSetting) throws -> SettingValue {
        let title = setting.title, mode = model.value(of: .mode)?.title ?? loc("this mode")
        guard let offered = model.camera.choices[setting], !offered.isEmpty else {
            if setting == .mode { throw Refusal(loc("The mode can only be changed on the camera")) }
            throw Refusal(CameraStatus.exposure.contains(setting) ? loc("\(title) is up to the camera in \(mode)") : loc("\(title) cannot be changed now"))
        }
        // A lens that starts at f/4 does not take f/2.8, and nobody should have to guess what it took instead.
        if let value = offered.typed(text, in: setting, within: setting == .kelvin ? 100 : 0.34) { return value }
        if text == "Auto" { throw Refusal(loc("\(title) has no Auto in \(mode)")) }
        let numbers = offered.filter { $0.amount != nil }
        guard let start = numbers.first, let end = numbers.last, numbers.count > 1 else { throw Refusal(loc("There is no \(setting.words) \(text) here")) }
        throw Refusal(loc("\(title) goes from \(start.title) to \(end.title), so not to \(setting == .aperture ? "f/" : "")\(text)"))
    }

    private static func spoken(_ value: SettingValue, of setting: CameraSetting) -> String {
        switch setting {
        case .aperture, .shutterSpeed: value.isAuto ? "\(setting.title) \(value.title)" : value.name
        case .kelvin: loc("\(value.name.filter(\.isNumber)) kelvin")
        // "M" would be read out as "capital M".
        case .mode: ["M": loc("Manual"), "Av": loc("Aperture priority"), "Tv": loc("Shutter priority"), "P": loc("Program"), "Fv": loc("Flexible priority"), "B": loc("Bulb")][value.name] ?? value.title
        case .whiteBalance: value.title
        default: "\(setting.title) \(value.title)"
        }
    }

    // MARK: Everything else

    private func obey(_ command: SpokenCommand, waits: Bool, _ report: inout VoiceReport) async throws {
        if model.purchases.isBasic, command.needsPremium { throw Refusal(Premium.needed) }
        switch command {
        case .focus:
            guard model.isConnected, model.hasFrame else { throw Refusal(loc("Focusing needs the live view")) }
            model.focus.focusAgain()
            if waits { try await until(10) { model.focus.target?.result != .working } }
            report.add(loc("Focus"))
        case .record(let isOn):
            guard model.isConnected else { throw Refusal(loc("No camera is connected")) }
            if model.camera.isRecording != isOn {
                guard model.canRecord else { throw Refusal(model.camera.abilities.contains(.movie) ? loc("The camera is busy") : loc("This camera cannot record from the Mac")) }
                model.toggleMovie()
                try await until(20) { !model.isSwitchingMovie }
                guard (model.recordingSince != nil) == isOn else { throw Refusal(model.problem ?? loc("The camera did not answer")) }
            }
            report.add(command.words)
        case .nextSet(let name):
            guard let shoot = model.shoots.current else { throw Refusal(loc("Start a shoot first")) }
            let new = name ?? NextSet.name(after: shoot.setTitle, existing: model.shoots.sets())
            model.shoots.start(set: new)
            report.add(loc("Set \u{201C}\(new)\u{201D}"), spoken: "Set \(new)")
        case .act(let action): try act(action, &report)
        case .leave(let action):
            let desk = shownDesk
            if action == .compare, desk.isComparing { desk.toggleCompare() } else if action == .zoom, desk.current != nil { desk.zoom.zoom(to: nil) } else if action == .zoom, model.isZoomed { await model.zoom(to: nil, at: nil) }
            report.add(command.words)
        case .latest:
            guard !model.desk.items.isEmpty else { throw Refusal(loc("No photos yet")) }
            model.library.isOpen = false
            model.desk.show(at: 0)
            report.add(command.words)
        case .undo: try undo(&report)
        case .makeReference:
            guard model.onSet.useShown() else { throw Refusal(loc("No photos yet")) }
            let number = OnSet.number(model.onSet.reference?.name ?? "")
            report.add(loc("\(number) is the reference"), spoken: "\(number) is the reference")
        case .findFlaws:
            guard !model.desk.items.isEmpty else { throw Refusal(loc("No photos yet")) }
            model.onSet.findFlaws()
            report.add(loc("Looking for flaws"))
        case .showLiveView:
            model.library.isOpen = false
            model.desk.close()
            report.add(command.words)
        case .showPhotos:
            model.library.isOpen = true
            report.add(command.words)
        case .speakUp:
            voice.choices.answer = .voice
            report.add(command.words, spoken: command.words)
        case .shoot, .change, .stops, .warmth, .halt, .beQuiet, .stopListening: break
        }
    }

    /// The photos on screen, in the library or beside the live view.
    private var shownDesk: PhotoDesk { model.library.isOpen ? model.library.desk : model.desk }

    /// Marks go to the photo on show, or else to the newest, which stays in the filmstrip so that the live view goes on.
    /// Everything can be said twice and is still so: a button takes a mark away then, but words mean what they say.
    private func act(_ action: MarkAction, _ report: inout VoiceReport) throws {
        let desk = shownDesk
        if desk.current == nil, action == .zoom, !model.library.isOpen, model.hasFrame {
            if !model.isZoomed { model.toggleZoom() }
            return report.add(loc("Zoom"))
        }
        guard let newest = desk.items.first else { throw Refusal(loc("No photos yet")) }
        if action.marks {
            let photo = desk.current ?? newest
            if desk.current != nil { desk.run(action, isExact: true) } else {
                guard model.marks.set([photo.id: MarkButton.run([action], on: model.marks[photo.id]).marks], name: action.title) else { throw Refusal(loc("The mark was not saved")) }
            }
            voice.turned([:])
            return report.add("\(OnSet.number(photo.name)): \(action.title)", spoken: action.title)
        }
        if desk.current == nil { desk.show(at: 0) }
        if action.moves, desk.current?.id == newest.id, action == .previous, desk.items.count == 1 { throw Refusal(loc("There is only one photo")) }
        switch action {
        case .compare where desk.isComparing, .zoom where desk.zoom.isZoomed: break
        default: desk.run(action)
        }
        if action == .compare, !desk.isComparing { throw Refusal(loc("There is nothing to compare it with")) }
        report.add(action.title)
    }

    /// The last thing that was said counts, whether it turned the camera or marked a photo.
    private func undo(_ report: inout VoiceReport) throws {
        if !voice.lastTurned.isEmpty {
            let back = voice.lastTurned.sorted { $0.key.rawValue < $1.key.rawValue }
            for (setting, value) in back { model.set(setting, to: value) }
            voice.turned([:])
            return report.add(loc("Back to \(back.map { "\($0.key.title) \($0.value.title)" }.joined(separator: ", "))"), spoken: loc("Back to \(back.map { Self.spoken($0.value, of: $0.key) }.joined(separator: ", "))"))
        }
        guard let undo = model.marks.undo, undo.canUndo else { throw Refusal(loc("Nothing to undo")) }
        let name = undo.undoActionName
        undo.undo()
        report.add(name.isEmpty ? loc("Undone") : loc("Undone: \(name)"), spoken: loc("Undone"))
    }
}

extension ShootingModel {
    /// Finds the value that makes the photo brighter by so many stops, or darker below zero.
    /// - Parameters:
    ///   - named: nil takes the compensation, or `other` where everything is set by hand.
    func brighter(_ named: CameraSetting?, by stops: Double, manually other: CameraSetting) throws -> (setting: CameraSetting, value: SettingValue) {
        struct Refusal: LocalizedError { let errorDescription: String? }
        guard isConnected else { throw Refusal(errorDescription: loc("No camera is connected")) }
        let canCompensate = !camera.isManual && camera.choices[.exposureCompensation]?.isEmpty == false
        let setting = named ?? (canCompensate ? .exposureCompensation : other)
        guard let values = camera.choices[setting], !values.isEmpty else { throw Refusal(errorDescription: loc("\(setting.title) is up to the camera in \(value(of: .mode)?.title ?? loc("this mode"))")) }
        // On Auto it goes on from what the camera chose.
        guard let now = value(of: setting), let amount = now.amount ?? inUse(setting)?.amount else { throw Refusal(errorDescription: loc("\(setting.title) is on \(value(of: setting)?.title ?? loc("Auto"))")) }
        let wanted: Double = switch setting {
        case .aperture: amount * pow(2, -stops / 2)
        case .exposureCompensation: amount + stops
        default: amount * pow(2, stops)
        }
        guard let target = values.filter({ $0.amount != nil }).closest(to: SettingValue("", amount: wanted), in: setting), target != now else {
            throw Refusal(errorDescription: loc("\(setting.title) goes no further than \(now.title)"))
        }
        return (setting, target)
    }
}

private extension SpokenCommand {
    /// Whether the free version leaves it out.
    var needsPremium: Bool {
        switch self {
        case .record, .nextSet, .makeReference, .findFlaws, .speakUp: true
        default: false
        }
    }
}
