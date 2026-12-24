import Foundation

/// What the Mac saw in the photos of each shoot, one small file per shoot. Unlike what is read from the files again at
/// any time, a caption can be corrected by hand, so this is not a cache.
public struct DescriptionBook: Sendable {
    private struct Contents: Codable {
        var folder: String
        /// Under the place inside the shoot, so that the list stays short.
        var photos: [String: PhotoDescription]
    }

    public let place: URL

    public init(place: URL) { self.place = place }

    public func read(_ shoot: ShootFolder) -> [URL: PhotoDescription] {
        guard let data = try? Data(contentsOf: file(of: shoot)), let contents = try? PropertyListDecoder().decode(Contents.self, from: data),
              contents.folder == shoot.folder.path else { return [:] }
        return Dictionary(contents.photos.map { (URL(fileURLWithPath: contents.folder + "/" + $0.key), $0.value) }) { $1 }
    }

    /// - Parameter descriptions: all of the shoot. What is missing is forgotten.
    public func write(_ descriptions: [URL: PhotoDescription], of shoot: ShootFolder) throws {
        let start = shoot.folder.path + "/"
        let photos = descriptions.filter { $0.key.path.hasPrefix(start) }.map { (String($0.key.path.dropFirst(start.count)), $0.value) }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try encoder.encode(Contents(folder: shoot.folder.path, photos: Dictionary(photos) { $1 })).write(to: file(of: shoot), options: .atomic)
    }

    /// For a folder that is no longer there, because it moved with its photos.
    public func remove(_ shoot: ShootFolder) { try? FileManager.default.removeItem(at: file(of: shoot)) }

    private func file(of shoot: ShootFolder) -> URL {
        // Stable from one launch to the next, unlike Swift's own hash.
        let name = shoot.folder.path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return place.appendingPathComponent(String(name, radix: 16) + ".plist")
    }
}
