import Foundation

/// What was read from photos before, one small file per shoot, so that opening a shoot again takes no reading.
/// It can be deleted at any time; everything in it is read from the photos again.
public struct FactsCache: Sendable {
    /// A photo counts as unchanged while its size and date are the same.
    public struct Entry: Codable, Equatable, Sendable {
        public var size: Int
        public var modified: Date
        public var facts: PhotoFacts
        public var check: PhotoCheck?

        public init(size: Int, modified: Date, facts: PhotoFacts, check: PhotoCheck? = nil) {
            (self.size, self.modified, self.facts, self.check) = (size, modified, facts, check)
        }
    }

    private struct Contents: Codable {
        /// Raised when the way photos are read changes, so that older notes are read again.
        static let current = 2
        var version = current
        var folder: String
        var photos: [String: Entry]
    }

    public let place: URL

    public init(place: URL) { self.place = place }

    public func entries(of shoot: ShootFolder) -> [URL: Entry] {
        guard let data = try? Data(contentsOf: file(of: shoot)),
              let contents = try? PropertyListDecoder().decode(Contents.self, from: data),
              contents.version == Contents.current, contents.folder == shoot.folder.path else { return [:] }
        return Dictionary(uniqueKeysWithValues: contents.photos.map { (URL(fileURLWithPath: $0.key), $0.value) })
    }

    public func save(_ entries: [URL: Entry], of shoot: ShootFolder) throws {
        let contents = Contents(folder: shoot.folder.path, photos: Dictionary(uniqueKeysWithValues: entries.map { ($0.key.path, $0.value) }))
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try encoder.encode(contents).write(to: file(of: shoot), options: .atomic)
    }

    private func file(of shoot: ShootFolder) -> URL {
        // Stable from one launch to the next, unlike Swift's own hash.
        let name = shoot.folder.path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return place.appendingPathComponent(String(name, radix: 16) + ".plist")
    }
}
