import Foundation
import Shoots

/// One photo on disk: a RAW, its JPEG, or both.
public struct PhotoRecord: Identifiable, Equatable, Sendable {
    /// The folder and the name without an ending, the same address the marks are kept under.
    public let id: URL
    public var files: [URL]
    /// Bytes of all its files.
    public var size: Int
    public var modified: Date
    public var facts: PhotoFacts?

    public init(id: URL, files: [URL], size: Int, modified: Date, facts: PhotoFacts? = nil) {
        self.id = id
        self.files = files
        self.size = size
        self.modified = modified
        self.facts = facts
    }

    /// The photos that these files are, in the same order. A RAW and its JPEG are one. What is no photo is left out.
    public static func photos(from files: [URL]) -> [PhotoRecord] {
        var places: [URL: Int] = [:], photos: [PhotoRecord] = []
        for file in files where PhotoKinds.isPhoto(file) {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
            let id = ShootFiles.setFolder(of: file).appendingPathComponent(file.deletingPathExtension().lastPathComponent)
            let date = values.contentModificationDate ?? .distantPast, size = values.fileSize ?? 0
            if let place = places[id] {
                guard !photos[place].files.contains(file) else { continue }
                photos[place].files.append(file)
                photos[place].size += size
                photos[place].modified = min(photos[place].modified, date)
            } else {
                places[id] = photos.count
                photos.append(PhotoRecord(id: id, files: [file], size: size, modified: date))
            }
        }
        return photos
    }

    public var name: String { id.lastPathComponent }
    /// When it was taken, or else when its file was written.
    public var date: Date { facts?.taken ?? modified }
    public var hasRaw: Bool { files.contains(where: PhotoKinds.isRaw) }
    public var hasPicture: Bool { files.contains { !PhotoKinds.isRaw($0) } }

    /// The file that stands for the photo on screen: of a pair the RAW. A Canon RAW has the whole picture inside as a JPEG,
    /// while the JPEG beside it is smaller if the camera is set that way. RAWs of other makers would first have to be developed.
    /// Nil for a photo that is not a file yet.
    public var shown: URL? { files.first(where: PhotoKinds.hasWholePicture) ?? finished }
    /// The JPEG of a pair, which other apps can read too. The RAW if there is no JPEG.
    public var finished: URL? { files.first { ["jpg", "jpeg"].contains($0.pathExtension.lowercased()) } ?? files.first }

    /// "RAW + JPEG"
    public var kind: String {
        var kinds: [String] = []
        for file in files.sorted(by: { PhotoKinds.isRaw($0) && !PhotoKinds.isRaw($1) }) {
            let kind = PhotoKinds.isRaw(file) ? "RAW" : ["jpg", "jpeg"].contains(file.pathExtension.lowercased())
                ? "JPEG" : file.pathExtension.uppercased()
            if !kinds.contains(kind) { kinds.append(kind) }
        }
        return kinds.joined(separator: " + ")
    }
}

public enum PhotoKinds {
    /// Canon and Sony first. macOS can open the others, for photos from elsewhere.
    static let raw: Set<String> = ["cr3", "cr2", "crw", "arw", "nef", "raf", "dng", "orf", "rw2", "pef"]
    static let finished: Set<String> = ["jpg", "jpeg", "hif", "heic", "heif", "tif", "tiff", "png"]

    static func hasWholePicture(_ file: URL) -> Bool { ["cr3", "cr2"].contains(file.pathExtension.lowercased()) }
    public static func isRaw(_ file: URL) -> Bool { raw.contains(file.pathExtension.lowercased()) }
    public static func isPhoto(_ file: URL) -> Bool { isRaw(file) || finished.contains(file.pathExtension.lowercased()) }
}
