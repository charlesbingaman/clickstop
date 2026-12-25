import Foundation

/// The photos of a shoot that are already on disk.
public enum ShootFiles {
    /// The RAW files of the cameras that Clickstop controls.
    static let raw = ["cr3", "cr2", "crw", "arw"]
    static let extensions = raw + ["jpg", "jpeg", "hif"]

    /// Rough copies for the client are kept in this folder of the shoot, under the photo's name with this ending.
    public static let previewFolder = "Client Previews"
    public static let previewEnding = " preview"

    /// Whether a file is such a copy, and not a photo of the shoot.
    public static func isPreview(_ file: URL) -> Bool {
        file.deletingLastPathComponent().lastPathComponent == previewFolder && file.deletingPathExtension().lastPathComponent.contains(previewEnding)
    }

    /// The folder that holds both halves of a RAW and JPEG pair.
    public static func setFolder(of file: URL) -> URL {
        let folder = file.deletingLastPathComponent()
        return ["RAW", "JPEG"].contains(folder.lastPathComponent) ? folder.deletingLastPathComponent() : folder
    }

    /// One entry for each photo, newest first.
    public static func photos(in shoot: Shoot) -> [[URL]] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let all = FileManager.default.enumerator(at: shoot.folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        var groups: [URL: (files: [URL], date: Date)] = [:]
        while let file = all?.nextObject() as? URL {
            guard extensions.contains(file.pathExtension.lowercased()) else { continue }
            let id = setFolder(of: file).appendingPathComponent(file.deletingPathExtension().lastPathComponent)
            let date = (try? file.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast
            groups[id, default: ([], date)].files.append(file)
            groups[id]!.date = min(groups[id]!.date, date)
        }
        return groups.sorted { ($0.value.date, $0.key.path) > ($1.value.date, $1.key.path) }
            .map { $0.value.files.sorted { $0.path < $1.path } }
    }
}
