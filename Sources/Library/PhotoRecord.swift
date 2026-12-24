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

    public var name: String { id.lastPathComponent }
    /// When it was taken, or else when its file was written.
    public var date: Date { facts?.taken ?? modified }
    public var hasRaw: Bool { files.contains(where: PhotoKinds.isRaw) }
    public var hasPicture: Bool { files.contains { !PhotoKinds.isRaw($0) } }

    /// The JPEG of a pair opens faster than the RAW.
    public var quickest: URL { files.first { ["jpg", "jpeg"].contains($0.pathExtension.lowercased()) } ?? files[0] }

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
    /// Canon first. macOS can open the others, for photos from elsewhere.
    static let raw: Set<String> = ["cr3", "cr2", "crw", "nef", "arw", "raf", "dng", "orf", "rw2", "pef"]
    static let finished: Set<String> = ["jpg", "jpeg", "hif", "heic", "heif", "tif", "tiff", "png"]

    public static func isRaw(_ file: URL) -> Bool { raw.contains(file.pathExtension.lowercased()) }
    public static func isPhoto(_ file: URL) -> Bool { isRaw(file) || finished.contains(file.pathExtension.lowercased()) }
}
