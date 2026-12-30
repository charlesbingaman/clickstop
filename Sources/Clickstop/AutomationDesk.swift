import AppKit
import Words
import Assist
import Automation
import Cameras
import Ingest
import Library
import Shoots
import Shortcuts

/// Does what shortcuts and scripts ask for, in the same way as the screens.
@MainActor
final class AutomationDesk: ScriptedApp {
    let events: AutomationEvents
    private let model: ShootingModel
    private let settings: ScreenSettings
    private let input: InputMonitor
    private let began = ContinuousClock.now
    /// The photos that arrived, in this order. A photo of two files is in here twice.
    private var arrived: [URL] = []

    /// - Parameter tool: for tests, in place of Apple's own that runs shortcuts.
    init(_ model: ShootingModel, _ settings: ScreenSettings, _ input: InputMonitor, tool: URL? = nil) {
        (self.model, self.settings, self.input) = (model, settings, input)
        events = tool.map { AutomationEvents(model, tool: $0) } ?? AutomationEvents(model)
        model.onPhoto = { [weak self] record, isWhole in
            guard let self else { return }
            arrived = arrived.suffix(2000) + [record.id]
            if isWhole { events.saved(record) }
        }
    }

    /// - Throws: in the free version, which scripts do not control.
    private func needPremium() throws {
        if model.purchases.isBasic { throw ScriptProblem("Shortcuts and scripts need Clickstop Premium.") }
    }

    // MARK: The camera

    var camera: CameraNote {
        CameraNote(name: model.cameraName, battery: model.camera.battery, photosLeft: model.camera.photosLeft,
                   isRecording: model.camera.isRecording || model.recordingSince != nil, isInSeries: model.series.isRunning)
    }

    func connected() async throws {
        // Connecting takes about five seconds, and a script may have just started the app.
        while !model.isConnected, model.isConnecting || ContinuousClock.now - began < .seconds(15) { try await Task.sleep(for: .milliseconds(100)) }
        guard model.isConnected else { throw ScriptProblem("No camera is connected to Clickstop.") }
    }

    func takePhoto(focusing: Bool?, waits: Bool) async throws -> [PhotoNote] {
        try needPremium()
        // A script may ask for the next one while the camera is still busy with the last.
        for _ in 0..<200 where model.isShooting { try await Task.sleep(for: .milliseconds(50)) }
        if model.series.isRunning { throw ScriptProblem("A series is running. Stop it first.") }
        if model.camera.isRecording { throw ScriptProblem("The camera is recording a movie.") }
        // What a shortcut takes by itself, after a photo came in, does not start it again. So this has to wait for the photo.
        if events.isOwn { return try await events.quietly { try await capture(focusing, waits: true) } }
        return try await capture(focusing, waits: waits)
    }

    private func capture(_ focusing: Bool?, waits: Bool) async throws -> [PhotoNote] {
        let before = arrived.count
        guard let shot = model.takePhoto(autofocus: focusing) else { throw ScriptProblem("The camera is busy.") }
        if let fault = await shot.value { throw ScriptProblem("No photo was taken. \(fault.localizedDescription)") }
        guard waits else { return [] }
        let end = ContinuousClock.now + .seconds(60)
        // The camera announces a photo only after the exposure.
        while model.hasPhotosOnTheWay || arrived.count == before, model.isConnected, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
        var new: [URL] = []
        for photo in arrived.dropFirst(before) where !new.contains(photo) { new.append(photo) }
        guard !new.isEmpty else { throw ScriptProblem("The photo was taken, but has not arrived on this Mac. It is on the memory card.") }
        return photos(with: new.reversed().map(\.path))
    }

    func focus() async throws {
        try needPremium()
        guard model.hasFrame else { throw ScriptProblem("Focusing needs the live view.") }
        guard !model.isShooting, !model.series.isRunning else { throw ScriptProblem("The camera is busy.") }
        guard model.focus.canAim else { throw ScriptProblem("This camera cannot be focused from the computer.") }
        model.focus.focusAgain()
        for _ in 0..<500 where model.focus.target?.result == .working { try await Task.sleep(for: .milliseconds(20)) }
        if model.focus.target?.result == .failed { throw ScriptProblem("The camera could not focus.") }
    }

    func startSeries(photos: Int?, every seconds: Double?) async throws {
        try needPremium()
        guard !model.series.isRunning else { throw ScriptProblem("A series is running already.") }
        let own = model.series.plan
        if let photos {
            var plan = SeriesPlan()
            (plan.rounds, plan.interval) = (photos, seconds ?? own.interval)
            model.series.plan = plan
        }
        // What is set up in the app stays as it is.
        defer { model.series.plan = own }
        if let reason = model.series.plan.problem(on: model.camera) { throw ScriptProblem("The series did not start. \(reason)") }
        model.startSeries(autofocus: nil)
        guard model.series.isRunning else { throw ScriptProblem("The camera is busy.") }
        events.isOwnSeries = events.isOwn
    }

    func stopSeries() { model.series.stop() }

    func record(_ isOn: Bool?) async throws {
        try needPremium()
        let isRecording = model.camera.isRecording
        guard isOn != isRecording else { return }
        guard model.canRecord else { throw ScriptProblem(model.camera.abilities.contains(.movie) ? "The camera is busy." : "This camera cannot record from the computer.") }
        model.toggleMovie()
        for _ in 0..<400 where model.isSwitchingMovie { try await Task.sleep(for: .milliseconds(50)) }
        guard (model.recordingSince != nil) != isRecording else { throw ScriptProblem(model.problem ?? "The camera did not answer.") }
    }

    // MARK: Its settings

    func value(of setting: SettingName) -> String { model.value(of: CameraSetting(setting))?.name ?? "" }

    func values(of setting: SettingName) -> [String] { model.camera.choices[CameraSetting(setting)]?.map(\.name) ?? [] }

    func change(_ setting: SettingName, to text: String) async throws -> String {
        try needPremium()
        // A color temperature counts only with the white balance on Kelvin.
        if setting == .kelvin, model.value(of: .whiteBalance)?.name != "Kelvin", model.camera.choices[.whiteBalance]?.contains(where: { $0.name == "Kelvin" }) == true {
            _ = try await change(.whiteBalance, to: "Kelvin")
        }
        let setting = CameraSetting(setting)
        guard let offered = model.camera.choices[setting], !offered.isEmpty else { throw ScriptProblem("The \(setting.words) cannot be changed from the Mac now.") }
        guard let value = offered.typed(text, in: setting, within: setting == .kelvin ? 100 : 0.5) else { throw ScriptProblem("The camera has no \(setting.words) \u{201C}\(text)\u{201D} now.") }
        return try await send(value, to: setting)
    }

    private func send(_ value: SettingValue, to setting: CameraSetting) async throws -> String {
        model.set(setting, to: value)
        let end = ContinuousClock.now + .seconds(3)
        while model.camera.values[setting] != value, model.isConnected, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        guard model.camera.values[setting] == value else { throw ScriptProblem("The camera did not take \(value.name) as \(setting.words). It is on \(model.camera.values[setting]?.name ?? "nothing").") }
        return value.name
    }

    func brighten(by stops: Double, with setting: SettingName?) async throws -> String {
        try needPremium()
        let (setting, value) = try model.brighter(setting.map(CameraSetting.init), by: stops, manually: model.voice.choices.stops)
        return "\(setting.title) \(try await send(value, to: setting))"
    }

    var setups: [SetupNote] { settings.setups.map { SetupNote(id: $0.id.uuidString, name: $0.name, summary: $0.summary) } }

    func use(setup id: String) async throws {
        try needPremium()
        guard let setup = settings.setups.first(where: { $0.id.uuidString == id }) else { throw ScriptProblem("This setup is not in Clickstop any more.") }
        // The next step of a shortcut finds the camera as the setup says.
        await settings.use(setup, on: model)?.value
    }

    // MARK: Shoots

    var shoot: ShootNote? { model.shoots.current.map(note) }

    private func note(_ shoot: Shoot) -> ShootNote { ShootNote(name: shoot.title, set: shoot.setTitle, folder: shoot.setFolder) }

    func startShoot(_ name: String, set: String) throws -> ShootNote {
        try needPremium()
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ScriptProblem("A shoot needs a name.") }
        guard !model.series.isRunning else { throw ScriptProblem("A series is running. Stop it first.") }
        let new = model.shoot(named: name, set: set)
        events.quietly { model.startShoot(new) }
        guard let shoot else { throw ScriptProblem("The shoot did not start.") }
        return shoot
    }

    func startSet(_ name: String?) throws -> ShootNote {
        try needPremium()
        guard let current = model.shoots.current else { throw ScriptProblem("Start a shoot first.") }
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        events.quietly { model.shoots.start(set: name.isEmpty ? NextSet.name(after: current.setTitle, existing: model.shoots.sets()) : name) }
        guard let shoot else { throw ScriptProblem("The set did not start.") }
        return shoot
    }

    // MARK: Photos

    var photos: [PhotoNote] { model.desk.items.map { note($0.record) } }

    func photos(with ids: [String]) -> [PhotoNote] { ids.compactMap(record).map(note) }

    private func record(_ id: String) -> PhotoRecord? {
        let photo = URL(fileURLWithPath: id)
        return model.desk.place(of: photo).map { model.desk.items[$0].record } ?? model.library.record(photo)
    }

    private func note(_ record: PhotoRecord) -> PhotoNote {
        let marks = model.marks[record.id]
        let shoot = model.shoots.recent.first { record.id.path.hasPrefix($0.folder.path + "/") }
        let folder = record.id.deletingLastPathComponent()
        // Of a focus stack, the folder above its own.
        let parts = shoot.map { folder.path.dropFirst($0.folder.path.count).split(separator: "/").map(String.init) } ?? []
        return PhotoNote(id: record.id.path, files: record.files, file: record.finished, shoot: shoot?.title ?? "", set: parts.first.flatMap { SeriesFolders.isSeries($0) ? nil : $0 } ?? "", taken: record.date,
                         stars: marks.stars, flag: marks.flag.flatMap { FlagName(rawValue: $0.rawValue) } ?? .none, label: marks.color.flatMap { LabelName(rawValue: $0.rawValue) } ?? .none)
    }

    func mark(_ ids: [String], _ change: MarkChange) throws -> [PhotoNote] {
        let records = ids.compactMap(record)
        guard !records.isEmpty else { throw ScriptProblem("These photos are not in Clickstop.") }
        if let stars = change.stars, !(0...5).contains(stars) { throw ScriptProblem("A photo can have 0 to 5 stars.") }
        var new: [URL: PhotoMarks] = [:]
        for record in records {
            var marks = model.marks[record.id]
            if let flag = change.flag { marks.flag = PhotoMarks.Flag(rawValue: flag.rawValue) }
            if let stars = change.stars { marks.stars = stars }
            if let label = change.label { marks.color = PhotoMarks.Color(rawValue: label.rawValue) }
            new[record.id] = marks
        }
        let name = records.count == 1 ? "Mark by Script" : "Mark \(records.count) Photos by Script"
        guard events.quietly({ model.marks.set(new, name: name) }) else { throw ScriptProblem("The marks were not saved.") }
        return records.map(note)
    }

    func sendToLightroom(_ ids: [String]) throws {
        guard model.lightroom.isInstalled else { throw ScriptProblem("Set up Lightroom Classic first, in Settings > Lightroom.") }
        let records = ids.compactMap(record)
        guard !records.isEmpty else { throw ScriptProblem("These photos are not in Clickstop.") }
        model.desk.sendToLightroom(records.map { CullItem($0) })
    }

    // MARK: Commands

    var commands: [CommandNote] {
        KeyCommand.allCases.filter(\.isForScripts).map {
            CommandNote(id: $0.rawValue, title: $0.title, section: $0.sections.first?.rawValue ?? "", key: settings.keys.shortcut(for: $0)?.title ?? "")
        }
    }

    func run(command id: String) throws {
        try needPremium()
        guard let command = KeyCommand(rawValue: id), command.isForScripts else { throw ScriptProblem("Clickstop has no such command.") }
        guard input.run(command) else { throw ScriptProblem("\u{201C}\(command.title)\u{201D} is not possible right now.") }
    }
}

extension CameraSetting {
    /// Both use the same names, which a test checks.
    init(_ name: SettingName) { self = CameraSetting(rawValue: name.rawValue) ?? .mode }

    /// Inside a sentence.
    var words: String { self == .iso ? title : title.inSentence }
}

extension KeyCommand {
    /// Not what only turns a page on screen or needs a key held down. The camera's settings have an action of their own.
    var isForScripts: Bool {
        guard setting == nil, !Self.modes.contains(self) else { return false }
        return ![.valueUp, .valueDown, .resetValue, .typeValue, .assistants, .nameShoot, .judgeCard, .joinDay].contains(self)
    }
}
