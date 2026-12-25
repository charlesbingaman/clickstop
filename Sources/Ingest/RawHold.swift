import Foundation

/// Decides which RAW files can stay on the card because their JPEG is on the Mac. A RAW without a
/// JPEG, or whose JPEG could not be copied, is never left behind.
public struct RawHold<Item> {
    private var held: [(photo: String, item: Item)] = []
    /// Photos whose JPEG arrived before their RAW was announced.
    private var safe: [String] = []

    public init() {}

    public var isEmpty: Bool { held.isEmpty }
    public var items: [Item] { held.map(\.item) }

    public static func isRaw(_ fileName: String) -> Bool { ["CR3", "CR2", "CRW", "ARW"].contains((fileName as NSString).pathExtension.uppercased()) }

    /// - Parameter photo: tells the photos apart, the same for the RAW and its JPEG.
    /// - Returns: true if the RAW can stay on the card already. Otherwise it waits for its JPEG.
    public mutating func hold(_ item: Item, of photo: String) -> Bool {
        if let index = safe.lastIndex(of: photo) {
            safe.remove(at: index)
            return true
        }
        held.append((photo, item))
        return false
    }

    /// A JPEG is on the Mac.
    /// - Returns: its RAW, which can stay on the card. Nil if there is none, or not yet.
    public mutating func jpegIsSafe(_ photo: String) -> Item? {
        if let raw = release(photo) { return raw }
        safe.append(photo)
        // A camera whose numbering starts again repeats its names, so old ones must not count for a new RAW.
        if safe.count > 5 { safe.removeFirst() }
        return nil
    }

    /// Takes back the RAW of a photo whose JPEG did not come. It has to be copied.
    public mutating func release(_ photo: String) -> Item? {
        held.firstIndex { $0.photo == photo }.map { held.remove(at: $0).item }
    }

    public mutating func releaseAll() -> [Item] {
        defer { held = [] }
        return held.map(\.item)
    }
}
