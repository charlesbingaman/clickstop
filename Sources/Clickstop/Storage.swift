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
    private static let demo = FileManager.default.temporaryDirectory
        .appendingPathComponent(isTest ? "Clickstop tests \(ProcessInfo.processInfo.processIdentifier)" : "Clickstop demo", isDirectory: true)

    static let isTryout = arguments.contains("--demo") || library != nil
    static let folder = isTryout || isTest ? demo : ownPlace(.applicationSupportDirectory)
    /// May be deleted at any time.
    static let caches = isTryout || isTest ? demo : ownPlace(.cachesDirectory)
    static let defaults: UserDefaults = {
        guard isTryout || isTest, let own = UserDefaults(suiteName: isTest ? "app.opentether.tests" : "app.opentether.tryout") else { return .standard }
        if isTest { own.removePersistentDomain(forName: "app.opentether.tests") }
        return own
    }()
    /// Holds the shoots.
    static let photos: URL = {
        if isTryout || isTest { return library ?? demo.appendingPathComponent("Photos", isDirectory: true) }
        // The app's earlier names. Photos that are already there stay together with new ones.
        let older = ["OpenTether", "Detent"].map { place(.picturesDirectory, $0) }.first { FileManager.default.fileExists(atPath: $0.path) }
        return older ?? place(.picturesDirectory, "Clickstop")
    }()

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
