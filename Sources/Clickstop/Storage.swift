import AppKit

/// Where the app keeps what it needs. To try it out, `--demo` starts with a simulated camera, and `--library <folder>`
/// with other photos than one's own and no camera. Then nothing reaches one's photos, marks and choices, the real camera, or Lightroom.
enum Storage {
    private static let arguments = ProcessInfo.processInfo.arguments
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
        if isTest {
            atexit {
                try? FileManager.default.removeItem(at: Storage.demo)
                let name = "app.opentether.tests.\(ProcessInfo.processInfo.processIdentifier)"
                UserDefaults.standard.removePersistentDomain(forName: name)
                CFPreferencesAppSynchronize(name as CFString)
                try? FileManager.default.removeItem(at: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/\(name).plist"))
            }
        }
        return folder
    }()

    static let isTryout = arguments.contains("--demo") || library != nil
    /// A second copy with a simulated camera, which the guided tour opens. It begins empty each time and leaves nothing behind.
    static let isPractice = arguments.contains("--practice") && arguments.contains("--demo") && library == nil
    static let folder = isTryout || isTest ? demo : ownPlace(.applicationSupportDirectory)
    /// May be deleted at any time.
    static let caches = isTryout || isTest ? demo : ownPlace(.cachesDirectory)
    static let defaults: UserDefaults = {
        // In the test's own folder, because two test runs at the same time would find each other's cameras.
        let name = isTest ? (ProcessInfo.processInfo.environment["BY_NAME"] == "1" ? "app.opentether.tests.\(ProcessInfo.processInfo.processIdentifier)" : demo.appendingPathComponent("settings").path) : isPractice ? "app.opentether.practice" : "app.opentether.tryout"
        guard isTryout || isTest, let own = UserDefaults(suiteName: name) else { return .standard }
        if isTest || isPractice { own.removePersistentDomain(forName: name) }
        // Practice is of no use with other keys and another layout than one's own.
        if isPractice { for key in ["shortcuts", "controls", "screen", "look"] { own.set(UserDefaults.standard.object(forKey: key), forKey: key) } }
        return own
    }()
    /// What was learned in the guided tour. The practice copy writes it too, so it is the same for both.
    static let lessons = isTest ? defaults : UserDefaults(suiteName: "app.opentether.guide") ?? defaults
    /// Holds the shoots.
    static let photos: URL = {
        if isTryout || isTest { return library ?? demo.appendingPathComponent("Photos", isDirectory: true) }
        // The app's earlier names. Photos that are already there stay together with new ones.
        let older = ["OpenTether", "Detent"].map { place(.picturesDirectory, $0) }.first { FileManager.default.fileExists(atPath: $0.path) }
        return older ?? place(.picturesDirectory, "Clickstop")
    }()

    /// When the practice copy quits.
    static func clearPractice() {
        guard isPractice else { return }
        try? FileManager.default.removeItem(at: demo)
        defaults.removePersistentDomain(forName: "app.opentether.practice")
    }

    static func place(_ directory: FileManager.SearchPathDirectory, _ name: String) -> URL {
        FileManager.default.urls(for: directory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }

    /// False while an older copy of the app still works in the folder that is to get the new name.
    static var hasNewName: Bool { folder.lastPathComponent != olderName }
    private static let olderName = "Detent"

    private static func ownPlace(_ directory: FileManager.SearchPathDirectory) -> URL {
        let copies = Bundle.main.bundleIdentifier.map(NSRunningApplication.runningApplications(withBundleIdentifier:)) ?? []
        return renamed(place(directory, "Clickstop"), from: place(directory, olderName), isInUse: copies.contains { $0 != .current })
    }

    /// The app was called Detent before. Its folder gets the new name in one step, and a link stays in the old place, so that
    /// an older copy of the app and the plug-in in an open Lightroom go on with the same files. If that is not possible now,
    /// everything stays in the old folder until the next start.
    static func renamed(_ folder: URL, from older: URL, isInUse: Bool) -> URL {
        let files = FileManager.default
        // A link in the old place does not count: the folder has moved then.
        guard !files.fileExists(atPath: folder.path),
              (try? files.attributesOfItem(atPath: older.path))?[.type] as? FileAttributeType == .typeDirectory else { return folder }
        guard !isInUse, (try? files.moveItem(at: older, to: folder)) != nil else { return older }
        if (try? files.createSymbolicLink(at: older, withDestinationURL: folder)) == nil,
           (try? files.moveItem(at: folder, to: older)) != nil { return older }
        return folder
    }
}
