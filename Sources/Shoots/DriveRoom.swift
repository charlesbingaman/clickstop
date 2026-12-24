import Foundation

/// How much still fits on a drive, counted in photos.
public struct DriveRoom: Equatable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        case plenty, low, almostFull
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    public let name: String
    public let free: Int64
    /// How much one photo takes, with its JPEG if there is one.
    public let photoSize: Int64

    /// Above most RAW files, until the first photos say more.
    public static let usualPhoto: Int64 = 60_000_000
    /// The Mac needs some of the drive for itself.
    private static let reserve: Int64 = 1_000_000_000

    public init(name: String, free: Int64, photoSize: Int64) {
        self.name = name
        self.free = free
        self.photoSize = max(photoSize, 1_000_000)
    }

    public var photos: Int { Int(max(0, free - Self.reserve) / photoSize) }

    public var level: Level {
        if photos < 20 { return .almostFull }
        return photos < 200 || free < 5_000_000_000 ? .low : .plenty
    }
}
