import Foundation
import Shoots

/// Remembers the marks of every photo between launches, by where the photo is.
@MainActor
final class MarkBook: ObservableObject {
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("OpenTether/marks.json")

    @Published private var marks: [String: PhotoMarks]

    init() {
        marks = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: PhotoMarks].self, from: $0) } ?? [:]
    }

    subscript(photo: Photo) -> PhotoMarks { marks[photo.id.path] ?? PhotoMarks() }

    func set(_ new: PhotoMarks, for photo: Photo) throws {
        marks[photo.id.path] = new.isEmpty ? nil : new
        try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(marks).write(to: Self.file, options: .atomic)
    }
}
