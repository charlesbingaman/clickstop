import Foundation

/// Where the second copy of a file belongs: at the same place below another folder.
public enum SecondPlace {
    /// - Returns: nil for a file that is not below the root.
    public static func folder(of file: URL, below root: URL, in second: URL) -> URL? {
        let base = root.standardizedFileURL.pathComponents, folder = file.deletingLastPathComponent().standardizedFileURL.pathComponents
        guard folder.starts(with: base) else { return nil }
        return folder.dropFirst(base.count).reduce(second) { $0.appendingPathComponent($1, isDirectory: true) }
    }

    /// The photos of a shoot, and what is written beside them, that the second place does not
    /// have at their full size.
    public static func missing(from shoot: Shoot, in second: URL) -> [URL] {
        let all = FileManager.default.enumerator(at: shoot.folder, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)
        func size(_ file: URL) -> Int? { (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize }
        var found: [URL] = []
        while let file = all?.nextObject() as? URL {
            guard (ShootFiles.extensions + ["xmp"]).contains(file.pathExtension.lowercased()),
                  let folder = folder(of: file, below: shoot.root, in: second) else { continue }
            let copy = size(folder.appendingPathComponent(file.lastPathComponent))
            // Lightroom may change a sidecar later. The one from the shoot is enough.
            if file.pathExtension.lowercased() == "xmp" ? copy == nil : copy != size(file) { found.append(file) }
        }
        return found.sorted { $0.path < $1.path }
    }
}
