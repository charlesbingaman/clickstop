import AppKit

/// Where the app keeps what it needs. To try it out, `--demo` starts with a simulated camera, and `--library <folder>`
/// with other photos than one's own and no camera. Then nothing reaches one's photos, marks and choices, the real camera, or Lightroom.
enum Storage {
    private static let arguments = Sandbox.arguments
    private static let library: URL? = arguments.firstIndex(of: "--library").flatMap { index in
        arguments.indices.contains(index + 1) ? URL(fileURLWithPath: arguments[index + 1], isDirectory: true) : nil
    }
    /// `swift test` runs parts of the app in a process of its own, which must not open the marks of the app that is in use.
    private static let isTest = arguments.contains { $0.contains(".xctest") }
    private static let demo: URL = {
        let name = isTest ? "Clickstop tests \(ProcessInfo.processInfo.processIdentifier)" : isPractice ? "Clickstop practice" : "Clickstop demo"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        // Here because everything that is kept is read from this folder, so nothing can have been read before.
        if isPractice { try? FileManager.default.removeItem(at: folder) }
        // Hundreds of test runs would fill the disk.
        if isTest { atexit { try? FileManager.default.removeItem(at: Storage.demo) } }
        return folder
    }()

    static let isTryout = arguments.contains("--demo") || library != nil
    /// A second copy with a simulated camera, which the guided tour opens. It begins empty each time and leaves nothing behind.
    static let isPractice = arguments.contains("--practice") && arguments.contains("--demo") && library == nil
    static let folder = isTryout || isTest ? demo : place(.applicationSupportDirectory, "Clickstop")
    /// May be deleted at any time.
    static let caches = isTryout || isTest ? demo : place(.cachesDirectory, "Clickstop")
    static let defaults: UserDefaults = {
        if isTest { return TestDefaults() }
        let name = isPractice ? "app.clickstop.practice" : "app.clickstop.tryout"
        guard isTryout, let own = UserDefaults(suiteName: name) else {
            bringSettings(from: "app.opentether.OpenTether", to: .standard)
            return .standard
        }
        if isPractice { own.removePersistentDomain(forName: name) }
        // Practice is of no use with other keys and another layout than one's own.
        if isPractice { for key in ["shortcuts", "controls", "screen", "look"] { own.set(UserDefaults.standard.object(forKey: key), forKey: key) } }
        return own
    }()
    /// What was learned in the guided tour. The practice copy writes it too, so it is the same for both.
    static let lessons: UserDefaults = {
        guard !isTest, let own = UserDefaults(suiteName: "app.clickstop.guide") else { return defaults }
        bringSettings(from: "app.opentether.guide", to: own)
        return own
    }()

    /// The app's hidden name changed before its first release, and macOS keeps settings by that name. The old ones stay as they are.
    static func bringSettings(from older: String, to new: UserDefaults) {
        let done = "hasOlderSettings"
        // The sandbox does not let the app see them.
        guard !Sandbox.isOn, !new.bool(forKey: done) else { return }
        for (key, value) in new.persistentDomain(forName: older) ?? [:] where new.object(forKey: key) == nil { new.set(value, forKey: key) }
        new.set(true, forKey: done)
    }

    /// Holds the shoots.
    static let photos: URL = {
        if isTryout || isTest { return library ?? demo.appendingPathComponent("Photos", isDirectory: true) }
        // The app's first name. Photos that are already there stay together with new ones.
        let older = place(.picturesDirectory, "OpenTether")
        return FileManager.default.fileExists(atPath: older.path) ? older : place(.picturesDirectory, "Clickstop")
    }()

    /// When the practice copy quits.
    static func clearPractice() {
        guard isPractice else { return }
        try? FileManager.default.removeItem(at: demo)
        defaults.removePersistentDomain(forName: "app.clickstop.practice")
    }

    static func place(_ directory: FileManager.SearchPathDirectory, _ name: String) -> URL {
        // The sandbox has a Pictures folder of its own that only points to the real one.
        if Sandbox.isOn, directory == .picturesDirectory { return Sandbox.home.appendingPathComponent("Pictures/\(name)", isDirectory: true) }
        return FileManager.default.urls(for: directory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }
}
