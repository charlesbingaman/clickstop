import Foundation

/// Puts photos of the same moment together, so that a burst is judged as one.
public struct PhotoGroups: Equatable, Sendable {
    /// Places in the list of photos, in order. A photo on its own is a group of one.
    public private(set) var groups: [Range<Int>] = []
    private var groupOfPhoto: [Int] = []

    public init() {}

    /// The longest pause inside a group, in seconds. Nil keeps every photo on its own.
    public static let pauses: [Double?] = [nil, 0.5, 1, 2, 5, 10, 30]

    /// - Parameters:
    ///   - photos: in the order they were taken.
    ///   - different: true if two neighbors do not show the same thing, even if little time lies between them.
    public init(_ photos: [PhotoRecord], pause: Double?, different: (Int, Int) -> Bool = { _, _ in false }) {
        var start = 0
        for index in photos.indices {
            if index > start, !Self.belong(photos[index - 1], photos[index], pause) || different(index - 1, index) {
                groups.append(start..<index)
                start = index
            }
        }
        if !photos.isEmpty { groups.append(start..<photos.count) }
        for (number, group) in groups.enumerated() { groupOfPhoto += Array(repeating: number, count: group.count) }
    }

    private static func belong(_ a: PhotoRecord, _ b: PhotoRecord, _ pause: Double?) -> Bool {
        // Without the camera's own time there is only the time the file was written, which says how fast the cable is.
        guard let pause, let first = a.facts?.taken, let second = b.facts?.taken else { return false }
        // The folders take longest to compare, so they come last. A shoot of thousands is gone through for each new photo.
        return abs(second.timeIntervalSince(first)) <= pause && a.facts?.camera == b.facts?.camera
            && a.id.deletingLastPathComponent() == b.id.deletingLastPathComponent()
    }

    public func group(of photo: Int) -> Range<Int>? { groupOfPhoto.indices.contains(photo) ? groups[groupOfPhoto[photo]] : nil }
    public func number(of photo: Int) -> Int? { groupOfPhoto.indices.contains(photo) ? groupOfPhoto[photo] : nil }

    /// The first photo of the next group, or of this or the previous one when going back.
    public func jump(from photo: Int, _ offset: Int) -> Int? {
        guard let number = number(of: photo), groups.indices.contains(number + offset) else { return nil }
        return groups[number + offset].lowerBound
    }
}
