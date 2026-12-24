import Foundation

/// The marks of every photo, by the photo's path without an ending. Each change is added to a journal at once,
/// which takes the same short time however many photos there are, and survives a crash.
public struct MarkStore: Sendable {
    private struct Change: Codable {
        let photo: String
        let marks: PhotoMarks
    }

    public private(set) var marks: [String: PhotoMarks]
    private let file: URL
    private var journal: URL { file.deletingPathExtension().appendingPathExtension("journal") }
    private var waiting = 0

    /// - Parameter file: a JSON file. The journal is kept beside it.
    public init(file: URL) {
        self.file = file
        marks = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: PhotoMarks].self, from: $0) } ?? [:]
        guard let log = try? Data(contentsOf: journal), !log.isEmpty else { return }
        for line in log.split(separator: 0x0A) {
            // The last line can be cut short if the Mac lost power. The rest still counts.
            guard let change = try? JSONDecoder().decode(Change.self, from: Data(line)) else { continue }
            marks[change.photo] = change.marks.isEmpty ? nil : change.marks
        }
        waiting = 1
        try? tidy()
    }

    public subscript(photo: String) -> PhotoMarks { marks[photo] ?? PhotoMarks() }

    public mutating func set(_ changes: [String: PhotoMarks]) throws {
        var lines = Data()
        for (photo, new) in changes.sorted(by: { $0.key < $1.key }) {
            lines += try JSONEncoder().encode(Change(photo: photo, marks: new)) + [0x0A]
        }
        // On disk first: a mark that shows is a mark that is kept.
        try append(lines)
        for (photo, new) in changes { marks[photo] = new.isEmpty ? nil : new }
        waiting += changes.count
        if waiting > 5000 { try? tidy() }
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
        try encoder.encode(marks).write(to: file, options: .atomic)
        try? FileManager.default.removeItem(at: journal)
        waiting = 0
    }
}
