import Foundation

/// What the app keeps for a photo, apart from the photo.
public protocol KeptForPhotos: Codable, Sendable {
    init()
    var isEmpty: Bool { get }
}

extension PhotoMarks: KeptForPhotos {
    public init() { self.init(flag: nil) }
}

extension Sketch: KeptForPhotos {
    public init() { self.init([]) }
}

public typealias MarkStore = PhotoStore<PhotoMarks>

/// The marks of every photo, or its drawings, by the photo's path without an ending. Each change is added to
/// a journal at once, which takes the same short time however many photos there are, and survives a crash.
public struct PhotoStore<Kept: KeptForPhotos>: Sendable {
    private struct Change: Codable {
        let photo: String
        /// Named so in the journals that are out there.
        let marks: Kept
    }

    public private(set) var all: [String: Kept]
    private let file: URL
    private var journal: URL { file.deletingPathExtension().appendingPathExtension("journal") }
    private var waiting = 0

    /// - Parameter file: a JSON file. The journal is kept beside it.
    public init(file: URL) {
        self.file = file
        all = [:]
        if let data = try? Data(contentsOf: file) {
            let kept = try? JSONDecoder().decode([String: Readable].self, from: data)
            all = (kept ?? [:]).compactMapValues(\.value)
            // Written anew without what could not be read, as from a later version of the app. So that is kept beside it.
            if all.count != kept?.count { Self.setAside(file) }
        }
        guard let log = try? Data(contentsOf: journal), !log.isEmpty else { return }
        let lines = log.split(separator: 0x0A)
        for (index, line) in lines.enumerated() {
            guard let change = try? JSONDecoder().decode(Change.self, from: Data(line)) else {
                // The last line can be cut short if the Mac lost power. The rest still counts.
                if index < lines.count - 1 { Self.setAside(journal) }
                continue
            }
            all[change.photo] = change.marks.isEmpty ? nil : change.marks
        }
        waiting = 1
        try? tidy()
    }

    /// Nil for what cannot be read, so that one entry does not cost all the others.
    private struct Readable: Decodable {
        let value: Kept?

        init(from decoder: Decoder) throws { value = try? Kept(from: decoder) }
    }

    /// Keeps a copy that is never written to again.
    private static func setAside(_ file: URL) {
        let name = "\(file.deletingPathExtension().lastPathComponent) not read \(Int(Date().timeIntervalSince1970)).\(file.pathExtension)"
        try? FileManager.default.copyItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent(name))
    }

    public subscript(photo: String) -> Kept { all[photo] ?? Kept() }

    public mutating func set(_ changes: [String: Kept]) throws {
        var lines = Data()
        for (photo, new) in changes.sorted(by: { $0.key < $1.key }) {
            lines += try JSONEncoder().encode(Change(photo: photo, marks: new)) + [0x0A]
        }
        // On disk first: what shows is kept.
        try append(lines)
        for (photo, new) in changes { all[photo] = new.isEmpty ? nil : new }
        waiting += changes.count
        if waiting > 5000 { try? tidy() }
    }

    /// Keeps the same for a folder's photos at another place too. Anything kept there before was for photos that are gone.
    public mutating func copy(from old: String, to new: String) throws {
        let start = old + "/", place = new + "/"
        var changes: [String: Kept] = [:]
        for photo in all.keys where photo.hasPrefix(place) { changes[photo] = Kept() }
        for (photo, kept) in all where photo.hasPrefix(start) { changes[place + photo.dropFirst(start.count)] = kept }
        if !changes.isEmpty { try set(changes) }
    }

    /// What is kept for photos counts for copies of them too, unless something is kept for the copy already.
    public mutating func share(_ copies: [URL: URL]) throws {
        var changes: [String: Kept] = [:]
        for (photo, copy) in copies where self[copy.path].isEmpty && !self[photo.path].isEmpty { changes[copy.path] = self[photo.path] }
        if !changes.isEmpty { try set(changes) }
    }

    /// Forgets what is kept for some photos.
    public mutating func forget(copies: [URL]) throws {
        let known = copies.map(\.path).filter { !self[$0].isEmpty }
        if !known.isEmpty { try set(Dictionary(known.map { ($0, Kept()) }) { first, _ in first }) }
    }

    /// Forgets all that is kept for the photos of a folder.
    public mutating func forget(_ folder: String) throws {
        let photos = all.keys.filter { $0.hasPrefix(folder + "/") }
        if !photos.isEmpty { try set(Dictionary(uniqueKeysWithValues: photos.map { ($0, Kept()) })) }
    }

    private func append(_ lines: Data) throws {
        if !FileManager.default.fileExists(atPath: journal.path) {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try lines.write(to: journal)
            return
        }
        let handle = try FileHandle(forWritingTo: journal)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: lines)
    }

    /// Writes one tidy file and empties the journal. A crash in between only repeats changes that are already in the file.
    public mutating func tidy() throws {
        guard waiting > 0 else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(all).write(to: file, options: .atomic)
        try? FileManager.default.removeItem(at: journal)
        waiting = 0
    }
}
