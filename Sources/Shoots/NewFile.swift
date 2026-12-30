import Foundation

extension Data {
    /// Writes a small file beside a photo, whole or not at all. On a full drive half a file would stay otherwise, and as nothing
    /// replaces a file that is there, it would stay for good. Fails if the name is taken.
    package func writeNew(to file: URL) throws {
        let partial = file.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).partial")
        do {
            try write(to: partial, options: .withoutOverwriting)
            try FileManager.default.moveItem(at: partial, to: file)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
    }
}
