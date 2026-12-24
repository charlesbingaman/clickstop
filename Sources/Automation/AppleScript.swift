#if canImport(AppKit)
import AppKit

// The Objective-C side of Resources/Clickstop.sdef, which gives each of these its name in AppleScript.

// MARK: Commands

/// A command that takes a while. The script waits, and Clickstop goes on.
class ScriptCommand: NSScriptCommand {
    @MainActor
    func act(on app: any ScriptedApp) async throws -> Any? { nil }

    final override func performDefaultImplementation() -> Any? {
        Self.answer(self) { try await self.act(on: $0) }
        return nil
    }

    /// Lets the script go on once the work is done, with its result or with what went wrong.
    static func answer(_ command: NSScriptCommand?, with work: @escaping @MainActor (any ScriptedApp) async throws -> Any?) {
        command?.suspendExecution()
        let isShortcut = ScriptCaller.isShortcut(command?.appleEvent)
        Task { @MainActor in
            do {
                let result = try await ScriptCaller.mayBeShortcut.withValue(isShortcut) { try await work(Scripted.ready()) }
                command?.goOn(with: result)
            } catch {
                command?.scriptErrorNumber = errAEEventFailed
                command?.scriptErrorString = error.localizedDescription
                command?.goOn(with: nil)
            }
        }
    }

    func argument<Value>(_ name: String) -> Value? { evaluatedArguments?[name] as? Value }
    var words: String { (directParameter as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    /// The photos the command is for: one, a list of them, or a description of some.
    @MainActor
    func photos() throws -> [String] {
        let given: [Any] = switch evaluatedReceivers ?? (directParameter as? NSScriptObjectSpecifier)?.objectsByEvaluatingSpecifier ?? directParameter {
        case let list as [Any]: list
        case let one?: [one]
        case nil: []
        }
        let photos = given.compactMap { (($0 as? NSScriptObjectSpecifier)?.objectsByEvaluatingSpecifier ?? $0) as? ScriptPhoto }
        guard !photos.isEmpty else { throw ScriptProblem("Say which photos, as in \u{201C}newest photo\u{201D}.") }
        return photos.map(\.uniqueID)
    }
}

private extension NSScriptCommand {
    /// Cocoa throws an Objective-C exception when it cannot hand a result to the script. Thrown through a Swift task, it would end the
    /// app a moment later. So Cocoa calls this from the run loop, where AppKit catches it.
    func goOn(with result: Any?) { perform(#selector(resumeExecution(withResult:)), with: result, afterDelay: 0, inModes: [.common]) }
}

@objc(ClickstopTakePhotoCommand) final class TakePhotoCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        try await app.connected()
        return try await app.takePhoto(focusing: argument("focusing"), waits: argument("waiting") ?? true).first.map(ScriptPhoto.init)
    }
}

@objc(ClickstopFocusCommand) final class FocusCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        try await app.connected()
        try await app.focus()
        return nil
    }
}

@objc(ClickstopStartSeriesCommand) final class StartSeriesCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        try await app.connected()
        let photos: Int? = argument("photos")
        if let photos, photos < 0 { throw ScriptProblem("A series needs a number of photos, or 0 to go on until it is stopped.") }
        try await app.startSeries(photos: photos, every: argument("seconds"))
        return nil
    }
}

@objc(ClickstopStopSeriesCommand) final class StopSeriesCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        app.stopSeries()
        return nil
    }
}

@objc(ClickstopStartMovieCommand) final class StartMovieCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        try await app.connected()
        try await app.record(true)
        return nil
    }
}

@objc(ClickstopStopMovieCommand) final class StopMovieCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        try await app.connected()
        try await app.record(false)
        return nil
    }
}

@objc(ClickstopAdjustExposureCommand) final class AdjustExposureCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        try await app.connected()
        guard let stops = directParameter as? Double else { throw ScriptProblem("Say by how many stops, as in \u{201C}adjust exposure 1\u{201D}.") }
        return try await app.brighten(by: stops, with: (argument("setting") as String?).flatMap(SettingName.init))
    }
}

@objc(ClickstopSetSettingCommand) final class SetSettingCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        guard let setting = SettingName(rawValue: words) else { throw ScriptProblem("There is no such camera setting.") }
        try await app.connected()
        return try await app.change(setting, to: argument("value") ?? "")
    }
}

@objc(ClickstopListValuesCommand) final class ListValuesCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        guard let setting = SettingName(rawValue: words) else { throw ScriptProblem("There is no such camera setting.") }
        try await app.connected()
        return app.values(of: setting)
    }
}

@objc(ClickstopUseSetupCommand) final class UseSetupCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        guard let setup = app.setups.first(where: { $0.name.localizedCaseInsensitiveCompare(words) == .orderedSame }) else { throw ScriptProblem("There is no setup \u{201C}\(words)\u{201D}.") }
        try await app.use(setup: setup.id)
        return nil
    }
}

@objc(ClickstopStartShootCommand) final class StartShootCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? { try app.startShoot(words, set: argument("set") ?? "").folder as NSURL }
}

@objc(ClickstopStartSetCommand) final class StartSetCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? { try app.startSet(words.isEmpty ? nil : words).set }
}

@objc(ClickstopSendToLightroomCommand) final class SendToLightroomCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        try app.sendToLightroom(photos())
        return nil
    }
}

@objc(ClickstopDoCommandCommand) final class DoCommandCommand: ScriptCommand {
    override func act(on app: any ScriptedApp) async throws -> Any? {
        guard let command = app.commands.first(where: { $0.title.localizedCaseInsensitiveCompare(words) == .orderedSame || $0.id == words }) else {
            throw ScriptProblem("There is no command \u{201C}\(words)\u{201D}. The names are in \u{201C}command names\u{201D}.")
        }
        try app.run(command: command.id)
        return nil
    }
}

// MARK: Photos

/// A photo of the shoot, as a script sees it.
@MainActor
@objc(ClickstopScriptPhoto) final class ScriptPhoto: NSObject {
    private let photo: PhotoNote
    /// Its marks may have changed since the script asked for it.
    private var now: PhotoNote { Scripted.app?.photos(with: [photo.id]).first ?? photo }

    init(_ photo: PhotoNote) { self.photo = photo }

    @objc var uniqueID: String { photo.id }
    @objc var name: String { photo.name }
    @objc var file: NSURL? { now.file.map { $0 as NSURL } }
    @objc var files: [NSURL] { now.files.map { $0 as NSURL } }
    @objc var shootName: String { photo.shoot }
    @objc var setName: String { photo.set }
    @objc var taken: Date { photo.taken }

    @objc var stars: Int {
        get { now.stars }
        set { change(MarkChange(stars: newValue)) }
    }
    @objc var flag: String {
        get { now.flag.rawValue }
        set { change(MarkChange(flag: FlagName(rawValue: newValue))) }
    }
    @objc var label: String {
        get { now.label.rawValue }
        set { change(MarkChange(label: LabelName(rawValue: newValue))) }
    }

    private func change(_ change: MarkChange) {
        let command = NSScriptCommand.current()
        do {
            guard let app = Scripted.app else { throw ScriptProblem("Clickstop is not ready yet.") }
            _ = try ScriptCaller.mayBeShortcut.withValue(ScriptCaller.isShortcut(command?.appleEvent)) { try app.mark([photo.id], change) }
        } catch {
            command?.scriptErrorNumber = errAEEventFailed
            command?.scriptErrorString = error.localizedDescription
        }
    }

    override var objectSpecifier: NSScriptObjectSpecifier? {
        // Not the class description of the running app: SwiftUI has a class of its own for that, which has none.
        guard let app = NSScriptClassDescription(for: NSApplication.self) else { return nil }
        return NSUniqueIDSpecifier(containerClassDescription: app, containerSpecifier: nil, key: "scriptPhotos", uniqueID: photo.id)
    }
}

// MARK: The app

extension NSApplication {
    private func setting(_ setting: SettingName) -> String { Scripted.app?.value(of: setting) ?? "" }

    /// The next line of a script waits until the camera has taken the value.
    private func change(_ setting: SettingName, _ text: String) {
        ScriptCommand.answer(NSScriptCommand.current()) { app in
            try await app.connected()
            _ = try await app.change(setting, to: text)
            return nil
        }
    }

    @objc var scriptPhotos: [ScriptPhoto] { Scripted.app?.photos.map(ScriptPhoto.init) ?? [] }
    /// Otherwise AppleScript would ask each photo of the shoot for its address.
    @objc(valueInScriptPhotosWithUniqueID:) func scriptPhoto(id: Any) -> ScriptPhoto? { (id as? String).flatMap { Scripted.app?.photos(with: [$0]).first }.map(ScriptPhoto.init) }
    @objc var scriptNewestPhoto: ScriptPhoto? { Scripted.app?.photos.first.map(ScriptPhoto.init) }

    @objc var scriptCameraName: String? { Scripted.app?.camera.name }
    @objc var scriptIsConnected: Bool { Scripted.app?.camera.name != nil }
    @objc var scriptBattery: NSNumber? { Scripted.app?.camera.battery.map { $0 as NSNumber } }
    @objc var scriptPhotosLeft: NSNumber? { Scripted.app?.camera.photosLeft.map { $0 as NSNumber } }
    @objc var scriptIsRecording: Bool { Scripted.app?.camera.isRecording ?? false }
    @objc var scriptIsInSeries: Bool { Scripted.app?.camera.isInSeries ?? false }

    @objc var scriptMode: String { get { setting(.mode) } set { change(.mode, newValue) } }
    @objc var scriptShutterSpeed: String { get { setting(.shutterSpeed) } set { change(.shutterSpeed, newValue) } }
    @objc var scriptAperture: String { get { setting(.aperture) } set { change(.aperture, newValue) } }
    @objc var scriptISO: String { get { setting(.iso) } set { change(.iso, newValue) } }
    @objc var scriptCompensation: String { get { setting(.exposureCompensation) } set { change(.exposureCompensation, newValue) } }
    @objc var scriptWhiteBalance: String { get { setting(.whiteBalance) } set { change(.whiteBalance, newValue) } }
    @objc var scriptKelvin: String { get { setting(.kelvin) } set { change(.kelvin, newValue) } }

    @objc var scriptShootName: String? { Scripted.app?.shoot?.name }
    @objc var scriptSetName: String? { Scripted.app?.shoot?.set }
    @objc var scriptShootFolder: NSURL? { Scripted.app?.shoot.map { $0.folder as NSURL } }
    @objc var scriptSetupNames: [String] { Scripted.app?.setups.map(\.name) ?? [] }
    @objc var scriptCommandNames: [String] { Scripted.app?.commands.map(\.title) ?? [] }
}
#endif
