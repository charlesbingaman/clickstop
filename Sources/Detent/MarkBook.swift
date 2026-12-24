import Combine
import Foundation
import Shoots

/// The marks of every photo, kept between launches, with any number of steps to undo.
@MainActor
final class MarkBook: ObservableObject {
    private var store: MarkStore
    /// The window's own, so that Undo and Redo in the Edit menu name the last mark.
    weak var undo: UndoManager?
    /// The photos whose marks are new, for views that show only one of them.
    let changed = PassthroughSubject<[URL], Never>()
    /// Told about each change, for passing marks on to Lightroom.
    var onChange: ([URL]) -> Void = { _ in }
    /// Told which photos an undo or redo touched, so that they can be shown again, and what to say about it.
    var onUndo: ([URL], String) -> Void = { _, _ in }
    var onProblem: (Error) -> Void = { _ in }

    init(file: URL = Storage.folder.appendingPathComponent("marks.json")) { store = MarkStore(file: file) }

    subscript(photo: URL) -> PhotoMarks { store[photo.path] }
    /// By the path without an ending.
    var all: [String: PhotoMarks] { store.marks }

    /// One step to undo, however many photos it marks. False if the marks could not be kept.
    @discardableResult
    func set(_ new: [URL: PhotoMarks], name: String) -> Bool {
        let changes = new.filter { self[$0.key] != $0.value }
        guard !changes.isEmpty else { return true }
        let old = Dictionary(uniqueKeysWithValues: changes.keys.map { ($0, self[$0]) })
        do {
            objectWillChange.send()
            try store.set(Dictionary(uniqueKeysWithValues: changes.map { ($0.key.path, $0.value) }))
        } catch {
            onProblem(error)
            return false
        }
        undo?.registerUndo(withTarget: self) { book in
            MainActor.assumeIsolated {
                let text = book.undo?.isRedoing == true ? "Redone: \(name)" : "Undone: \(name)"
                if book.set(old, name: name) { book.onUndo(Array(old.keys), text) }
            }
        }
        undo?.setActionName(name)
        changed.send(Array(changes.keys))
        onChange(Array(changes.keys))
        return true
    }

    /// For marks that were given before the photo was copied. There is nothing to undo.
    func set(_ marks: PhotoMarks, for photo: URL) {
        objectWillChange.send()
        do { try store.set([photo.path: marks]) } catch { onProblem(error) }
        changed.send([photo])
        onChange([photo])
    }

    func tidy() { try? store.tidy() }
}
