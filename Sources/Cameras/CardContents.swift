import Foundation

/// One photo file on the memory card.
public struct CardFile: Sendable, Equatable, Identifiable {
    public let object: CameraObject
    /// When it was taken, by the camera's own clock. The camera does not say which time zone
    /// that is, so it is kept as if it were GMT and must be shown as GMT too.
    public let taken: Date

    public init(object: CameraObject, taken: Date) {
        self.object = object
        self.taken = taken
    }

    public var id: UInt32 { object.handle }
    public var name: String { object.fileName }
    public var size: Int { object.size }
}

public struct CardContents: Sendable, Equatable {
    /// Oldest first.
    public var photos: [CardFile] = []
    /// Films are counted but not offered: a file over 4 GB does not fit the camera's size field,
    /// so a cut-off copy could not be told from a complete one.
    public var movies = 0

    public init() {}
}
