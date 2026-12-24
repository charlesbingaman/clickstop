import Combine
import Foundation
import Shoots

/// The marks and drawings of every photo, kept between launches, with any number of steps to undo.
@MainActor
final class MarkBook: ObservableObject {
    private var store: MarkStore
    private var sketches: PhotoStore<Sketch>
    /// The window's own, so that Undo and Redo in the Edit menu name the last mark.
    weak var undo: UndoManager?
    /// The photos whose marks are new, for views that show only one of them.
    let changed = PassthroughSubject<[URL], Never>()
    /// Told about each change, for passing marks on to Lightroom.
    var onChange: ([URL]) -> Void = { _ in }
    /// Told which photos an undo or redo touched, so that they can be shown again, and what to say about it.
    var onUndo: ([URL], String) -> Void = { _, _ in }
    /// Sent after an undo or redo, for a view that covers the photos.
    let undone = PassthroughSubject<Void, Never>()
    var onProblem: (Error) -> Void = { _ in }

    init(file: URL = Storage.folder.appendingPathComponent("marks.json")) {
        store = MarkStore(file: file)
        sketches = PhotoStore(file: file.deletingLastPathComponent().appendingPathComponent("drawings.json"))
    }

    subscript(photo: URL) -> PhotoMarks { store[photo.path] }
    /// By the path without an ending.
    var all: [String: PhotoMarks] { store.all }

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
        remember(name, Array(old.keys)) { $0.set(old, name: name) }
        changed.send(Array(changes.keys))
        onChange(Array(changes.keys))
        return true
    }

    private func remember(_ name: String, _ photos: [URL], _ takeBack: @escaping @MainActor (MarkBook) -> Bool) {
        undo?.registerUndo(withTarget: self) { book in
            MainActor.assumeIsolated {
                let text = book.undo?.isRedoing == true ? "Redone: \(name)" : "Undone: \(name)"
                guard takeBack(book) else { return }
                book.onUndo(photos, text)
                book.undone.send()
            }
        }
        undo?.setActionName(name)
    }

    // MARK: Drawings

    func sketch(on photo: URL) -> Sketch { sketches[photo.path] }

    /// One step to undo. False if the drawing could not be kept.
    @discardableResult
    func draw(_ new: Sketch, on photo: URL, name: String) -> Bool {
        let old = sketch(on: photo)
        guard new != old else { return true }
        do {
            objectWillChange.send()
            try sketches.set([photo.path: new])
        } catch {
            onProblem(error)
            return false
        }
        remember(name, [photo]) { $0.draw(old, on: photo, name: name) }
        changed.send([photo])
        return true
    }

    /// For marks that were given before the photo was copied. There is nothing to undo.
    func set(_ marks: PhotoMarks, for photo: URL) {
        objectWillChange.send()
        do { try store.set([photo.path: marks]) } catch { onProblem(error) }
        changed.send([photo])
        onChange([photo])
    }

    func tidy() {
        try? store.tidy()
        try? sketches.tidy()
    }
}
