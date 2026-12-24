import Foundation

/// Saves photos into dated folders. A photo appears under its final name only
/// once it is complete, and an existing file is never replaced.
public struct PhotoStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public func save(_ object: CameraObject, from session: CameraSession, date: Date = Date()) async throws -> URL {
        let files = FileManager.default
        let folder = root.appendingPathComponent(Self.folderName(for: date), isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        let partial = folder.appendingPathComponent(".\(UUID().uuidString).partial")
        try Data().write(to: partial, options: .withoutOverwriting)
        do {
            let handle = try FileHandle(forWritingTo: partial)
            defer { try? handle.close() }
            try await session.download(object) { try handle.write(contentsOf: $0) }
            try handle.synchronize()
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }

        // Moving fails if the name is taken, so two downloads cannot claim the same one.
        let name = Self.safeName(object.fileName) as NSString
        for attempt in 1...9999 {
            var candidate = name.deletingPathExtension + (attempt == 1 ? "" : "-\(attempt)")
            if !name.pathExtension.isEmpty { candidate += "." + name.pathExtension }
            let destination = folder.appendingPathComponent(candidate)
            if files.fileExists(atPath: destination.path) { continue }
            do {
                try files.moveItem(at: partial, to: destination)
                return destination
            } catch where files.fileExists(atPath: destination.path) {
                continue
            }
        }
        // The complete photo is left in place rather than deleted.
        throw CocoaError(.fileWriteFileExists)
    }

    static func folderName(for date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func safeName(_ name: String) -> String {
        let cleaned = String(name.map { "/:\\\0".contains($0) ? "_" : $0 })
        return cleaned.hasPrefix(".") ? "_" + cleaned.dropFirst() : cleaned
    }
}
