import Foundation

/// Copies photos to the computer. A photo appears under its final name only
/// once it is complete, and an existing file is never replaced.
public enum PhotoStore {
    public static func save(_ object: CameraObject, from camera: any RemoteCamera, in folder: URL,
                            as fileName: String) async throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        let partial = folder.appendingPathComponent(".\(UUID().uuidString).partial")
        try Data().write(to: partial, options: .withoutOverwriting)
        do {
            let handle = try FileHandle(forWritingTo: partial)
            defer { try? handle.close() }
            try await camera.download(object) { try handle.write(contentsOf: $0) }
            try handle.synchronize()
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }

        // Moving fails if the name is taken, so two downloads cannot claim the same one.
        let name = safeName(fileName) as NSString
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

    static func safeName(_ name: String) -> String {
        let cleaned = String(name.map { "/:\\\0".contains($0) ? "_" : $0 })
        return cleaned.hasPrefix(".") ? "_" + cleaned.dropFirst() : cleaned
    }
}
