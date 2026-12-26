import AppKit

/// Apple's sandbox, which every app from the Mac App Store runs in. There the app sees its own files, the Pictures folder and
/// what someone chose in a panel or dropped on a window, and nothing else.
enum Sandbox {
    static let isOn = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    /// The user's own home folder. The sandbox gives apps another one, and paths through that would be of no use to Lightroom.
    static let home: URL = {
        guard isOn, let user = getpwuid(getuid()), let path = user.pointee.pw_dir else { return FileManager.default.homeDirectoryForCurrentUser }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }()

    /// "~/Pictures/Clickstop"
    static func short(_ folder: URL) -> String {
        guard isOn else { return (folder.path as NSString).abbreviatingWithTildeInPath }
        return folder.path == home.path || folder.path.hasPrefix(home.path + "/") ? "~" + folder.path.dropFirst(home.path.count) : folder.path
    }

    // MARK: Starting a second copy

    private static let note = FileManager.default.temporaryDirectory.appendingPathComponent("next start.json")

    /// macOS drops the arguments that a sandboxed app gives to another copy of itself. Without them that copy would take over
    /// the real camera, so they wait here until it starts.
    static func leave(_ arguments: [String]) throws {
        try JSONEncoder().encode(arguments).write(to: note, options: .atomic)
    }

    /// What this copy was started with, from the copy before or from the command line.
    static let arguments: [String] = {
        let own = ProcessInfo.processInfo.arguments
        guard isOn, let written = (try? FileManager.default.attributesOfItem(atPath: note.path))?[.modificationDate] as? Date else { return own }
        defer { try? FileManager.default.removeItem(at: note) }
        // An old one is from a copy that never started.
        guard Date().timeIntervalSince(written) < 20, let left = (try? Data(contentsOf: note)).flatMap({ try? JSONDecoder().decode([String].self, from: $0) }) else { return own }
        return own + left
    }()
}

/// Remembers the folders that someone has chosen, so that the sandboxed app may use them again after a restart.
/// Outside the sandbox it has nothing to do.
@MainActor
final class FolderAccess {
    static let shared = FolderAccess()
    private static let key = "folderAccess"
    private var open: [String: URL] = [:]
    private var watch: NSObjectProtocol?

    /// Before anything reads a folder. Drives that are plugged in later are opened when they come.
    func start() {
        guard Sandbox.isOn, watch == nil else { return }
        watch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.openAll() }
        }
        openAll()
    }

    func keep(_ folders: [URL]) {
        guard Sandbox.isOn else { return }
        var saved = saved
        for folder in folders {
            // A dropped folder is only open for a moment.
            _ = folder.startAccessingSecurityScopedResource()
            guard let bookmark = try? folder.bookmarkData(options: .withSecurityScope) else { continue }
            let place = Self.place(of: folder)
            saved[place] = bookmark
            open[place] = folder
        }
        Storage.defaults.set(saved, forKey: Self.key)
    }

    private var saved: [String: Data] { Storage.defaults.dictionary(forKey: Self.key) as? [String: Data] ?? [:] }

    /// Memory cards often have the same name, so the card itself counts too.
    private static func place(of folder: URL) -> String {
        let card = folder.path.hasPrefix("/Volumes/") ? (try? folder.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString : nil
        return folder.path + (card.map { "|" + $0 } ?? "")
    }

    private func openAll() {
        var renewed = saved
        for (place, bookmark) in saved where open[place] == nil {
            var isOld = false
            // Fails while the drive is away. The bookmark stays for when it is back.
            guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isOld),
                  folder.startAccessingSecurityScopedResource() else { continue }
            open[place] = folder
            if isOld, let new = try? folder.bookmarkData(options: .withSecurityScope) { renewed[place] = new }
        }
        if renewed != saved { Storage.defaults.set(renewed, forKey: Self.key) }
    }
}
