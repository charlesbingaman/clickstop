import CanonPTP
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
        let matches = (entries[Self.key(photo.name, photo.size)] ?? []).filter { $0.taken == nil || $0.taken == photo.taken }
        if matches.isEmpty { return .new }
        return matches.contains { FileManager.default.fileExists(atPath: $0.path) } ? .copied : .copiedAndGone
    }

    private mutating func remember(_ entry: Entry) {
        entries[Self.key(entry.name, entry.size), default: []].append(entry)
        if let taken = entry.taken { newest = max(newest ?? taken, taken) }
    }

    private static func key(_ name: String, _ size: Int) -> String { "\(name)|\(size)" }
}

/// Why a shoot is suggested, or not.
public enum Advice: Equatable, Sendable {
    /// Taken after the newest photo that was imported before.
    case newSinceLastImport
    /// Nothing was ever imported, so the last day on the card is the best guess.
    case latestDay
    /// An import that did not finish, or photos added to a shoot that was copied.
    case partlyCopied(Int)
    /// Older photos that were left on the card last time.
    case leftBehind
    case copied

    public var isSuggested: Bool {
        switch self {
        case .newSinceLastImport, .latestDay, .partlyCopied: return true
        case .leftBehind, .copied: return false
        }
    }

    /// - Parameters:
    ///   - copied: the files that were copied before.
    ///   - lastDay: the newest day on the card.
    public static func on(_ shoot: CardShoot, copied: Set<UInt32>, newest: Date?, lastDay: String) -> Advice {
        let done = shoot.shots.filter { $0.files.allSatisfy { copied.contains($0.id) } }.count
        if done == shoot.shots.count { return .copied }
        if done > 0 { return .partlyCopied(done) }
        guard let newest else { return shoot.day == lastDay ? .latestDay : .leftBehind }
        return shoot.end > newest ? .newSinceLastImport : .leftBehind
    }
}
