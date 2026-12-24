import AppKit
import Library
import Shoots

/// Hands photos to Lightroom Classic through the small plug-in that comes with the app.
@MainActor
final class LightroomLink: ObservableObject {
    enum State {
        case notInstalled, needsSetup, closed, starting
        /// Lightroom looks for plug-ins only when it opens, and ours came later.
        case needsReopening
        case turnedOff, notAnswering, ready
    }

    private static let lightroomID = "com.adobe.LightroomClassicCC7"
    private nonisolated static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    /// Lightroom Classic looks here for plug-ins when it opens.
    private nonisolated static let modules = support.appendingPathComponent("Adobe/Lightroom/Modules", isDirectory: true)
    private static let plugin = modules.appendingPathComponent("Clickstop.lrplugin", isDirectory: true)
    /// From when the app was called Detent, and OpenTether before that.
    private static func olderPlugins(in modules: URL = LightroomLink.modules) -> [URL] {
        ["Detent", "OpenTether"].map { modules.appendingPathComponent("\($0).lrplugin", isDirectory: true) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }
    private static var bundledPlugin: URL? { Bundle.main.url(forResource: "Clickstop", withExtension: "lrplugin") }

    @Published private(set) var state = State.notInstalled
    @Published private(set) var waiting = 0
    @Published private(set) var failed = 0
    @Published private(set) var problem: String?

    private let inbox = LightroomInbox(folder: Storage.folder.appendingPathComponent("Lightroom", isDirectory: true))
    private var watch: Task<Void, Never>?
    private var marksToSend: [URL: PhotoMarks] = [:]
    private var marking: Task<Void, Never>?

    init() { refresh() }

    func start() {
        // Made-up photos have no place in a real catalog, and the plug-in belongs to the app that is really used.
        guard watch == nil, !Storage.isTryout else { return }
        moveFromFirstName()
        replaceOlderPlugins()
        // A newer app brings a newer plug-in, but only where the user has set it up before.
        if FileManager.default.fileExists(atPath: Self.plugin.path), !isPluginCurrent { setUp() }
        refresh()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                self?.replaceOlderPlugins()
                self?.refresh()
            }
        }
    }

    var isInstalled: Bool { state != .notInstalled }

    func setUp() {
        guard !Storage.isTryout else { return }
        // The plug-in looks for photos under the app's new name.
        guard Storage.hasNewName else {
            problem = "Another copy of the app is open. Quit both, open Clickstop again, and set up Lightroom Classic then."
            return
        }
        problem = nil
        do {
            guard let source = Self.bundledPlugin else { throw CocoaError(.fileNoSuchFile) }
            try Self.add(source, to: Self.modules)
        } catch {
            problem = "The Lightroom plug-in could not be added. \(error.localizedDescription)"
        }
        refresh()
    }

    private static func add(_ source: URL, to modules: URL) throws {
        let files = FileManager.default, plugin = modules.appendingPathComponent("Clickstop.lrplugin", isDirectory: true)
        try files.createDirectory(at: modules, withIntermediateDirectories: true)
        if files.fileExists(atPath: plugin.path) { try files.removeItem(at: plugin) }
        try files.copyItem(at: source, to: plugin)
    }

    func open() {
        guard !Storage.isTryout, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.lightroomID) else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }

    /// The develop presets in Lightroom, as far as the plug-in has told.
    func presets() -> [LightroomPreset] { inbox.presets }
    func askForPresets() { if state == .ready { inbox.askForPresets() } }

    func send(_ photo: URL, to shoot: Shoot) throws {
        try inbox.add(photo: photo, to: shoot)
        refresh()
    }

    func describe(_ photo: URL, _ words: PhotoDescription) throws {
        // A moment later than the note that adds the photo, as the plug-in goes by the time.
        try inbox.describe(photo, caption: words.caption, keywords: words.keywords, date: Date().addingTimeInterval(0.01))
        refresh()
    }

    /// Marks can come faster than files are written, so this happens in the background. Only the newest marks of a photo count.
    func mark(_ photos: [URL: PhotoMarks]) {
        marksToSend.merge(photos) { $1 }
        guard marking == nil else { return }
        marking = Task {
            while !marksToSend.isEmpty {
                let batch = marksToSend
                marksToSend = [:]
                if let error = await Self.write(batch, to: inbox) {
                    problem = "The marks were not sent to Lightroom. \(error.localizedDescription)"
                }
            }
            marking = nil
            refresh()
        }
    }

    /// Call before the app quits.
    func finish() async { await marking?.value }

    nonisolated private static func write(_ marks: [URL: PhotoMarks], to inbox: LightroomInbox) async -> (any Error)? {
        do { try inbox.mark(marks) } catch { return error }
        return nil
    }

    func retryFailed() {
        do { try inbox.retryFailed() } catch { problem = error.localizedDescription }
        refresh()
    }

    /// The app was called OpenTether at first. Photos that wait from then must still arrive.
    private func moveFromFirstName() {
        let files = FileManager.default
        let older = Self.support.appendingPathComponent("OpenTether/Lightroom", isDirectory: true)
        let jobs = ((try? files.contentsOfDirectory(at: older, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "job" }
        if !jobs.isEmpty { try? files.createDirectory(at: inbox.folder, withIntermediateDirectories: true) }
        for job in jobs { try? files.moveItem(at: job, to: inbox.folder.appendingPathComponent(job.lastPathComponent)) }
    }

    /// An open Lightroom keeps the older plug-in until it quits: it goes on working, and Lightroom still needs its files then.
    private func replaceOlderPlugins() {
        guard Storage.hasNewName, NSRunningApplication.runningApplications(withBundleIdentifier: Self.lightroomID).isEmpty,
              let source = Self.bundledPlugin else { return }
        Self.replaceOlderPlugins(in: Self.modules, with: source)
    }

    /// Two plug-ins would look after the same photos, so the older one goes once the new one is there.
    /// Someone who never set up Lightroom gets no plug-in.
    static func replaceOlderPlugins(in modules: URL, with source: URL) {
        let older = olderPlugins(in: modules)
        guard !older.isEmpty, (try? add(source, to: modules)) != nil else { return }
        for plugin in older { try? FileManager.default.removeItem(at: plugin) }
    }

    private var isPluginCurrent: Bool {
        guard let bundled = Self.bundledPlugin else { return true }
        return FileManager.default.contentsEqual(atPath: bundled.path, andPath: Self.plugin.path)
    }

    private func whyNotRunning(since opened: Date?) -> State {
        let added = (try? Self.plugin.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate
        if let opened, let added, added > opened { return .needsReopening }
        // Lightroom needs a while to open, more so with a large catalog.
        if let opened, Date().timeIntervalSince(opened) < 60 { return .starting }
        return inbox.isPluginTurnedOff ? .turnedOff : .notAnswering
    }

    private func refresh() {
        let now: State
        if Storage.isTryout {
            now = .ready
        } else if NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.lightroomID) == nil {
            now = .notInstalled
        } else if !FileManager.default.fileExists(atPath: Self.plugin.path), Self.olderPlugins().isEmpty {
            now = .needsSetup
        } else if let lightroom = NSRunningApplication.runningApplications(withBundleIdentifier: Self.lightroomID).first {
            now = inbox.isPluginRunning() ? .ready : whyNotRunning(since: lightroom.launchDate)
        } else {
            now = .closed
        }
        // Publishing an unchanged value would redraw the screen for nothing.
        if state != now { state = now }
        let (waiting, failed) = (inbox.waiting, inbox.failed)
        if self.waiting != waiting { self.waiting = waiting }
        if self.failed != failed { self.failed = failed }
    }
}
