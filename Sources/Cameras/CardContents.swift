import Foundation

/// One photo or movie file on the memory card.
public struct CardFile: Sendable, Equatable, Identifiable {
    public let object: CameraObject
    /// When it was taken, by the camera's own clock. The camera does not say which time zone
    /// that is, so it is kept as if it were GMT and must be shown as GMT too.
    public let taken: Date
    /// Where the file is, if the Mac can open it by itself.
    public let url: URL?

    public init(object: CameraObject, taken: Date, url: URL? = nil) {
        self.object = object
        self.taken = taken
        self.url = url
    }

    public enum Kind: Sendable { case photo, movie }

    /// Nil for a file that is neither, such as the camera's own notes.
    public static func kind(of name: String) -> Kind? {
        switch (name as NSString).pathExtension.uppercased() {
        case "JPG", "JPEG", "CR3", "CR2", "CRW", "ARW", "HIF", "HEIC": return .photo
        case "MP4", "MOV", "CRM", "MXF": return .movie
        default: return nil
        }
    }

    public var isMovie: Bool { Self.kind(of: name) == .movie }

    public var id: UInt32 { object.handle }
    public var name: String { object.fileName }
    public var size: Int { object.size }
}

public struct CardContents: Sendable, Equatable {
    /// Oldest first.
    public private(set) var photos: [CardFile] = []
    /// Oldest first.
    public private(set) var movies: [CardFile] = []

    /// Photos and movies together, oldest first.
    public var files: [CardFile] { (photos + movies).sorted(by: Self.isEarlier) }

    public init() {}

    package mutating func add(_ file: CardFile) {
        switch CardFile.kind(of: file.name) {
        case .photo: photos.append(file)
        case .movie: movies.append(file)
        case nil: break
        }
    }

    package mutating func sort() {
        photos.sort(by: Self.isEarlier)
        movies.sort(by: Self.isEarlier)
    }

    private static func isEarlier(_ one: CardFile, _ other: CardFile) -> Bool { (one.taken, one.name) < (other.taken, other.name) }
}
