import Cameras
import Foundation

/// Remembers which photos have been copied from a card, also under another name, so that
/// they are not offered again. One line is added for each file, so a crash loses nothing.
public struct CopyLog: Sendable {
    private struct Entry: Codable {
        let name: String
        let size: Int
        /// Missing for photos copied while shooting: the camera does not say then.
        let taken: Date?
        let path: String
    }

    public enum Status: Equatable, Sendable {
        case new
        case copied
        /// Copied once, but the copy has since been moved, renamed or deleted.
        case copiedAndGone
    }

    private let file: URL
    private var entries: [String: [Entry]] = [:]
    /// When the newest photo that was imported from a card was taken.
    public private(set) var newest: Date?
    private var newestByCamera: [String: Date] = [:]

    public init(file: URL) {
        self.file = file
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
        // A line that was cut off by a crash is skipped. Its photo is then simply offered again.
        for line in text.split(separator: "\n") {
            if let entry = try? JSONDecoder().decode(Entry.self, from: Data(line.utf8)) { remember(entry) }
        }
    }

    public mutating func add(name: String, size: Int, taken: Date?, copy: URL) throws {
        let entry = Entry(name: name, size: size, taken: taken, path: copy.path)
        let line = Data("\n".utf8) + (try JSONEncoder().encode(entry))
        let files = FileManager.default
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !files.fileExists(atPath: file.path) { try Data().write(to: file, options: .withoutOverwriting) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
        remember(entry)
    }

    /// Name and exact size together identify a photo. The time settles it where both are known.
    public func status(of photo: CardFile) -> Status {
        if matches(photo).isEmpty { return .new }
        return copy(of: photo) == nil ? .copiedAndGone : .copied
    }

    /// The newest copy that is still where it was put.
    public func copy(of photo: CardFile) -> URL? {
        matches(photo).last { FileManager.default.fileExists(atPath: $0.path) }.map { URL(fileURLWithPath: $0.path) }
    }

    /// The same for the cameras a shoot was taken with. Another body, or a second photographer, may have taken older photos
    /// that are still new here. Nil if none of their photos was ever imported from a card.
    public func newest(for shoot: CardShoot) -> Date? {
        let cameras = Set(shoot.shots.filter { !$0.isMovie }.map { Self.camera($0.name) })
        // Movies may have another name than the photos of the same camera.
        return cameras.isEmpty ? newest : cameras.compactMap { newestByCamera[$0] }.min()
    }

    /// Canon begins each name with four characters that belong to the camera. The first is a line for Adobe RGB photos.
    private static func camera(_ name: String) -> String { String(name.dropFirst().prefix(3)) }

    private func matches(_ photo: CardFile) -> [Entry] {
        (entries[Self.key(photo.name, photo.size)] ?? []).filter { entry in
            // A card reader and the camera can give times that differ by the two seconds a card counts in.
            entry.taken.map { abs($0.timeIntervalSince(photo.taken)) <= 3 } ?? true
        }
    }

    private mutating func remember(_ entry: Entry) {
        entries[Self.key(entry.name, entry.size), default: []].append(entry)
        if let taken = entry.taken {
            newest = max(newest ?? taken, taken)
            newestByCamera[Self.camera(entry.name), default: taken] = max(newestByCamera[Self.camera(entry.name)] ?? taken, taken)
        }
    }

    private static func key(_ name: String, _ size: Int) -> String { "\(name)|\(size)" }
}

/// Why a shoot is suggested, or not.
public enum Advice: Equatable, Sendable {
    /// Taken after the newest photo that was imported from this camera before.
    case newSinceLastImport
    /// Nothing was ever imported from this camera, so the last day on the card is the best guess.
    case latestDay
    /// Some photos are copied. The rest is new if it was taken later, as after an import that was
    /// stopped. Otherwise it was probably left out on purpose.
    case partlyCopied(Int, restIsNew: Bool)
    /// Older photos that were left on the card last time.
    case leftBehind
    case copied

    public var isSuggested: Bool {
        switch self {
        case .newSinceLastImport, .latestDay, .partlyCopied(_, restIsNew: true): return true
        case .leftBehind, .copied, .partlyCopied(_, restIsNew: false): return false
        }
    }

    /// - Parameters:
    ///   - copied: the files that were copied before.
    ///   - newest: when the newest photo was taken that this camera's cards gave before.
    ///   - lastDay: the newest day on the card.
    public static func on(_ shoot: CardShoot, copied: Set<UInt32>, newest: Date?, lastDay: String) -> Advice {
        let rest = shoot.shots.filter { !$0.files.allSatisfy { copied.contains($0.id) } }
        guard let last = rest.last else { return .copied }
        if shoot.shots.contains(where: { $0.files.contains { copied.contains($0.id) } }) {
            return .partlyCopied(shoot.shots.count - rest.count, restIsNew: newest.map { last.taken >= $0 } ?? true)
        }
        guard let newest else { return shoot.day == lastDay ? .latestDay : .leftBehind }
        return shoot.end > newest ? .newSinceLastImport : .leftBehind
    }
}
