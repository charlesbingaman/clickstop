import Foundation

/// Trying the app out: `--demo` starts with a simulated camera, and `--library <folder>` with other photos than one's own.
/// Then nothing reaches one's photos, marks and choices, or Lightroom.
enum Tryout {
    private static let arguments = ProcessInfo.processInfo.arguments
    private static let library: URL? = arguments.firstIndex(of: "--library").flatMap { index in
        arguments.indices.contains(index + 1) ? URL(fileURLWithPath: arguments[index + 1], isDirectory: true) : nil
    }

    static let isOn = arguments.contains("--demo") || library != nil
    /// For everything that is made up.
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Detent demo", isDirectory: true)
    /// Holds the shoots, and takes the photos of the simulated camera.
    static let photos: URL? = isOn ? library ?? folder.appendingPathComponent("Photos", isDirectory: true) : nil
    static let defaults = isOn ? UserDefaults(suiteName: "app.opentether.tryout") ?? .standard : .standard
}
