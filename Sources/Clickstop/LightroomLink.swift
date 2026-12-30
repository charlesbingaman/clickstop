import AppKit
import Library
import Shoots
import Words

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
    private nonisolated static let support = Sandbox.home.appendingPathComponent("Library/Application Support", isDirectory: true)
    private nonisolated static let adobe = support.appendingPathComponent("Adobe/Lightroom", isDirectory: true)
    /// Lightroom Classic looks here for plug-ins when it opens.
    private nonisolated static let modules = adobe.appendingPathComponent("Modules", isDirectory: true)
    private static let plugin = modules.appendingPathComponent("Clickstop.lrplugin", isDirectory: true)
    private static var bundledPlugin: URL? { Bundle.main.url(forResource: "Clickstop", withExtension: "lrplugin") }

    @Published private(set) var state = State.notInstalled
    @Published private(set) var waiting = 0
    @Published private(set) var failed = 0
    @Published private(set) var problem: String?

    private nonisolated static let ownFolder = Storage.folder.appendingPathComponent("Lightroom", isDirectory: true)
    /// Lightroom may not look into the folder of a sandboxed app. Both can use the one that is chosen when the plug-in is set up.
    /// Until then the notes wait in the app's own.
    private static var notes: URL {
        Sandbox.isOn && !Storage.isTryout && mayUseFolder ? adobe.appendingPathComponent("Clickstop", isDirectory: true) : ownFolder
    }
    /// A sandboxed app may only use Lightroom's folder once it has been chosen in a panel.
    private nonisolated static var mayUseFolder: Bool { !Sandbox.isOn || FileManager.default.isWritableFile(atPath: adobe.path) }
    private var inbox = LightroomInbox(folder: notes)
    private var watch: Task<Void, Never>?
    private var marksToSend: [URL: PhotoMarks] = [:]
    private var looksToSend: [URL: LightroomLook] = [:]
    private var marking: Task<Void, Never>?
    private var refreshing: Task<Void, Never>?, counting: Task<Void, Never>?

    init() { refresh() }

    func start() {
        // Made-up photos have no place in a real catalog, and the plug-in belongs to the app that is really used.
        guard watch == nil, !Storage.isTryout else { return }
        // The app was called OpenTether at first. Photos that wait from then must still arrive.
        bringNotes(from: Self.support.appendingPathComponent("OpenTether/Lightroom", isDirectory: true))
        bringNotes(from: Self.ownFolder)
        // A newer app brings a newer plug-in, but only where the user has set it up before.
        // Nobody should meet a question about Lightroom's folder at the start, so without access this waits for the button.
        if Self.mayUseFolder, FileManager.default.fileExists(atPath: Self.plugin.path), !isPluginCurrent { setUp() }
        refresh()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                self?.refresh()
            }
        }
    }

    var isInstalled: Bool { state != .notInstalled }

    func setUp() {
        guard !Storage.isTryout else { return }
        problem = nil
        if !Self.mayUseFolder {
            let message = loc("Choose Lightroom\u{2019}s own folder, named Lightroom, to add the plug-in there. It is already open here.")
            guard let folder = ImportModel.pickFolder(from: Self.adobe, message: message) else { return }
            guard folder.standardizedFileURL.path == Self.adobe.path else {
                problem = loc("That was another folder. The plug-in belongs into \(Sandbox.short(Self.adobe)).")
                return
            }
        }
        do {
            guard let source = Self.bundledPlugin else { throw CocoaError(.fileNoSuchFile) }
            try Self.add(source, to: Self.modules)
            if Sandbox.isOn {
                inbox = LightroomInbox(folder: Self.notes)
                bringNotes(from: Self.ownFolder)
            }
        } catch {
            problem = loc("The Lightroom plug-in could not be added. \(error.localizedDescription)")
        }
        refresh()
    }

    private static func add(_ source: URL, to modules: URL) throws {
        let files = FileManager.default, plugin = modules.appendingPathComponent("Clickstop.lrplugin", isDirectory: true)
        try files.createDirectory(at: modules, withIntermediateDirectories: true)
        if files.fileExists(atPath: plugin.path) { try files.removeItem(at: plugin) }
        try files.copyItem(at: source, to: plugin)
        if let place { try Data(place.utf8).write(to: plugin.appendingPathComponent(placeName)) }
    }

    /// Tells the plug-in where the notes are, if not in the usual folder.
    private nonisolated static let placeName = "Place.lua"
    private nonisolated static let place = Sandbox.isOn ? "return 'Adobe/Lightroom/Clickstop'\n" : nil

    func open() {
        guard !Storage.isTryout, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.lightroomID) else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }

    /// The develop presets in Lightroom, as far as the plug-in has told.
    func presets() -> [LightroomPreset] { inbox.presets }
    func askForPresets() { if state == .ready { inbox.askForPresets() } }

    func send(_ photo: URL, to shoot: Shoot) throws {
        try inbox.add(photo: photo, to: shoot)
        refreshSoon()
    }

    func describe(_ photo: URL, _ words: PhotoDescription) throws {
        // A moment later than the note that adds the photo, as the plug-in goes by the time.
        try inbox.describe(photo, caption: words.caption, keywords: words.keywords, date: Date().addingTimeInterval(0.01))
        refreshSoon()
    }

    /// Marks can come faster than files are written, so this happens in the background. Only the newest marks of a photo count.
    func mark(_ photos: [URL: PhotoMarks]) {
        marksToSend.merge(photos) { $1 }
        sendNotes()
    }

    /// Exposure, white balance and crop. Lightroom gets them as settings that can be changed there.
    func adjust(_ photos: [URL: LightroomLook]) {
        looksToSend.merge(photos) { $1 }
        sendNotes()
    }

    private func sendNotes() {
        guard marking == nil else { return }
        marking = Task {
            while !marksToSend.isEmpty || !looksToSend.isEmpty {
                let (marks, looks) = (marksToSend, looksToSend)
                (marksToSend, looksToSend) = ([:], [:])
                if let error = await Self.write(marks, looks, to: inbox) {
                    problem = loc("The marks and adjustments were not sent to Lightroom. \(error.localizedDescription)")
                }
            }
            marking = nil
            refresh()
        }
    }

    /// Call before the app quits.
    func finish() async { await marking?.value }

    nonisolated private static func write(_ marks: [URL: PhotoMarks], _ looks: [URL: LightroomLook], to inbox: LightroomInbox) async -> (any Error)? {
        do {
            if !marks.isEmpty { try inbox.mark(marks) }
            // A moment later than the note that adds the photo and the one with a preset, as the plug-in goes by the time.
            if !looks.isEmpty { try inbox.adjust(looks, date: Date().addingTimeInterval(0.01)) }
        } catch { return error }
        return nil
    }

    func retryFailed() {
        do { try inbox.retryFailed() } catch { problem = error.localizedDescription }
        refresh()
    }

    private func bringNotes(from older: URL) {
        guard older != inbox.folder else { return }
        let files = FileManager.default
        let jobs = ((try? files.contentsOfDirectory(at: older, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "job" }
        if !jobs.isEmpty { try? files.createDirectory(at: inbox.folder, withIntermediateDirectories: true) }
        for job in jobs { try? files.moveItem(at: job, to: inbox.folder.appendingPathComponent(job.lastPathComponent)) }
    }

    private var isPluginCurrent: Bool {
        guard let bundled = Self.bundledPlugin else { return true }
        let files = FileManager.default
        func names(_ folder: URL) -> Set<String> { Set((try? files.contentsOfDirectory(atPath: folder.path)) ?? []) }
        let own = names(bundled)
        return names(Self.plugin) == own.union(Self.place == nil ? [] : [Self.placeName])
            && own.allSatisfy { files.contentsEqual(atPath: bundled.appendingPathComponent($0).path, andPath: Self.plugin.appendingPathComponent($0).path) }
            && (try? String(contentsOf: Self.plugin.appendingPathComponent(Self.placeName), encoding: .utf8)) == Self.place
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
        } else if !Self.mayUseFolder || !FileManager.default.fileExists(atPath: Self.plugin.path) {
            now = .needsSetup
        } else if let lightroom = NSRunningApplication.runningApplications(withBundleIdentifier: Self.lightroomID).first {
            now = inbox.isPluginRunning() ? .ready : whyNotRunning(since: lightroom.launchDate)
        } else {
            now = .closed
        }
        // Publishing an unchanged value would redraw the screen for nothing.
        if state != now { state = now }
        count()
    }

    /// An import sends thousands of photos in a row, and looking after each one would take ever longer.
    private func refreshSoon() {
        guard refreshing == nil else { return }
        refreshing = Task {
            try? await Task.sleep(for: .milliseconds(300))
            refreshing = nil
            refresh()
        }
    }

    /// While Lightroom is closed, tens of thousands of notes can wait. They are counted in the background.
    private func count() {
        guard counting == nil else { return }
        counting = Task {
            let (waiting, failed) = await Self.count(inbox)
            counting = nil
            if self.waiting != waiting { self.waiting = waiting }
            if self.failed != failed { self.failed = failed }
        }
    }

    nonisolated private static func count(_ inbox: LightroomInbox) async -> (Int, Int) { (inbox.waiting, inbox.failed) }
}
