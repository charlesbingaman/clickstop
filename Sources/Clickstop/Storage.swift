import Foundation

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
    static let folder = isTryout || isTest ? demo : place(.applicationSupportDirectory, "Clickstop")
    /// May be deleted at any time.
    static let caches = isTryout || isTest ? demo : place(.cachesDirectory, "Clickstop")
    static let defaults: UserDefaults = {
        guard isTryout || isTest, let own = UserDefaults(suiteName: isTest ? "app.opentether.tests" : "app.opentether.tryout") else { return .standard }
        if isTest { own.removePersistentDomain(forName: "app.opentether.tests") }
        return own
    }()
    /// Holds the shoots.
    static let photos: URL = {
        if isTryout || isTest { return library ?? demo.appendingPathComponent("Photos", isDirectory: true) }
        // The app's first name. Photos that are already there stay together with new ones.
        let older = place(.picturesDirectory, "OpenTether")
        return FileManager.default.fileExists(atPath: older.path) ? older : place(.picturesDirectory, "Clickstop")
    }()

    static func place(_ directory: FileManager.SearchPathDirectory, _ name: String) -> URL {
        FileManager.default.urls(for: directory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }
}
