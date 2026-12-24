import Foundation

/// Notes for the Lightroom Classic plug-in: one small file for each photo to add. They wait
/// on disk, so nothing is lost while Lightroom is closed or busy. The plug-in never
/// moves or copies a photo; it adds the file where it is.
public struct LightroomInbox: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    private var failedFolder: URL { folder.appendingPathComponent("failed", isDirectory: true) }
    /// The plug-in rewrites this file every few seconds.
    private var signOfLife: URL { folder.appendingPathComponent("plugin.txt") }

    public func add(photo: URL, to shoot: Shoot, date: Date = Date()) throws {
        guard !photo.path.contains("\n") else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let note = "photo=\(photo.path)\nshoot=\(shoot.folderTitle)\nset=\(shoot.setTitle)\n"
        // Names sort by time, so photos arrive in the order they were taken.
        let time = String(format: "%015.0f", date.timeIntervalSince1970 * 1000)
        try Data(note.utf8).write(to: folder.appendingPathComponent("\(time)-\(UUID().uuidString).job"), options: .atomic)
    }

    public var waiting: Int { jobs(in: folder).count }
    public var failed: Int { jobs(in: failedFolder).count }

    public func retryFailed() throws {
        for job in jobs(in: failedFolder) {
            try FileManager.default.moveItem(at: job, to: folder.appendingPathComponent(job.lastPathComponent))
        }
    }

    public func isPluginRunning(at date: Date = Date()) -> Bool {
        guard let text = try? String(contentsOf: signOfLife, encoding: .utf8), text != "stopped",
              let written = try? FileManager.default.attributesOfItem(atPath: signOfLife.path)[.modificationDate] as? Date
        else { return false }
        return date.timeIntervalSince(written) < 20
    }

    private func jobs(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "job" }
    }
}
