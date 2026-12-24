import Foundation

/// Where the app keeps what it needs. To try it out, `--demo` starts with a simulated camera, and `--library <folder>`
/// with other photos than one's own and no camera. Then nothing reaches one's photos, marks and choices, the real camera, or Lightroom.
enum Storage {
    private static let arguments = ProcessInfo.processInfo.arguments
    private static let library: URL? = arguments.firstIndex(of: "--library").flatMap { index in
        arguments.indices.contains(index + 1) ? URL(fileURLWithPath: arguments[index + 1], isDirectory: true) : nil
    }
    private static let demo = FileManager.default.temporaryDirectory.appendingPathComponent("Detent demo", isDirectory: true)

    static let isTryout = arguments.contains("--demo") || library != nil
    static let folder = isTryout ? demo : place(.applicationSupportDirectory, "Detent")
    /// May be deleted at any time.
    static let caches = isTryout ? demo : place(.cachesDirectory, "Detent")
    static let defaults = isTryout ? UserDefaults(suiteName: "app.opentether.tryout") ?? .standard : .standard
    /// Holds the shoots.
    static let photos: URL = {
        if isTryout { return library ?? demo.appendingPathComponent("Photos", isDirectory: true) }
        // The app's first name. Photos that are already there stay together with new ones.
        let older = place(.picturesDirectory, "OpenTether")
        return FileManager.default.fileExists(atPath: older.path) ? older : place(.picturesDirectory, "Detent")
    }()

    static func place(_ directory: FileManager.SearchPathDirectory, _ name: String) -> URL {
        FileManager.default.urls(for: directory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }
}
