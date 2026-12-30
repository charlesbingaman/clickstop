import Combine
import Foundation
import LiveTools
import Shoots
import Words

extension LiveTurn: KeptForPhotos {
    public init() { self = .none }
    public var isEmpty: Bool { self == .none }
}

extension PhotoAdjustment: KeptForPhotos {}

/// The marks and drawings of every photo, and how it is turned and adjusted on screen, kept between launches, with any number of steps to undo.
@MainActor
final class MarkBook: ObservableObject {
    private var store: MarkStore
    private var sketches: PhotoStore<Sketch>
    private var turns: PhotoStore<LiveTurn>
    private var adjustments: PhotoStore<PhotoAdjustment>
    /// The window's own, so that Undo and Redo in the Edit menu name the last mark.
    weak var undo: UndoManager?
    /// The photos whose marks are new, for views that show only one of them.
    let changed = PassthroughSubject<[URL], Never>()
    /// Told about each change, for passing marks on to Lightroom.
    var onChange: ([URL]) -> Void = { _ in }
    /// Photos with a new look.
    var onAdjust: ([URL]) -> Void = { _ in }
    /// Told which photos have just been picked, but not when Undo brings a pick back.
    var onPick: ([URL]) -> Void = { _ in }
    /// Told which photos an undo or redo touched, so that they can be shown again, and what to say about it.
    var onUndo: ([URL], String) -> Void = { _, _ in }
    /// Sent after an undo or redo, for a view that covers the photos.
    let undone = PassthroughSubject<Void, Never>()
    var onProblem: (Error) -> Void = { _ in }

    init(file: URL = Storage.folder.appendingPathComponent("marks.json")) {
        store = MarkStore(file: file)
        sketches = PhotoStore(file: file.deletingLastPathComponent().appendingPathComponent("drawings.json"))
        turns = PhotoStore(file: file.deletingLastPathComponent().appendingPathComponent("turns.json"))
        adjustments = PhotoStore(file: file.deletingLastPathComponent().appendingPathComponent("adjustments.json"))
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
        let picked = changes.keys.filter { changes[$0]?.flag == .pick && old[$0]?.flag != .pick }
        if !picked.isEmpty, undo?.isUndoing != true, undo?.isRedoing != true { onPick(picked) }
        return true
    }

    private func remember(_ name: String, _ photos: [URL], _ takeBack: @escaping @MainActor (MarkBook) -> Bool) {
        undo?.registerUndo(withTarget: self) { book in
            MainActor.assumeIsolated {
                let text = book.undo?.isRedoing == true ? loc("Redone: \(name)") : loc("Undone: \(name)")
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

    // MARK: Rotating

    /// How far a photo is turned on screen. Its file is as it was.
    func turn(of photo: URL) -> LiveTurn { turns[photo.path] }

    /// One step to undo, however many photos it turns. False if it could not be kept.
    @discardableResult
    func turn(_ photos: [URL], by degrees: Int) -> Bool {
        let new = Dictionary(photos.map { ($0, turn(of: $0).turned(by: degrees)) }) { first, _ in first }
        return turn(new, name: degrees < 0 ? loc("Rotate Left") : loc("Rotate Right"))
    }

    private func turn(_ new: [URL: LiveTurn], name: String) -> Bool {
        guard !new.isEmpty else { return false }
        let old = Dictionary(uniqueKeysWithValues: new.keys.map { ($0, turn(of: $0)) })
        do {
            objectWillChange.send()
            try turns.set(Dictionary(uniqueKeysWithValues: new.map { ($0.key.path, $0.value) }))
        } catch {
            onProblem(error)
            return false
        }
        remember(name, Array(new.keys)) { $0.turn(old, name: name) }
        changed.send(Array(new.keys))
        return true
    }

    // MARK: Adjusting

    /// How a photo is shown. Its file is as it was.
    func adjustment(of photo: URL) -> PhotoAdjustment { adjustments[photo.path] }

    /// One step to undo, however many photos it adjusts. False if it could not be kept.
    @discardableResult
    func adjust(_ new: [URL: PhotoAdjustment], name: String) -> Bool {
        let changes = new.filter { adjustment(of: $0.key) != $0.value }
        guard !changes.isEmpty else { return true }
        let old = Dictionary(uniqueKeysWithValues: changes.keys.map { ($0, adjustment(of: $0)) })
        guard keep(changes) else { return false }
        remember(name, Array(old.keys)) { $0.adjust(old, name: name) }
        return true
    }

    /// For a photo that has just arrived. There is nothing to undo.
    func adjust(_ new: PhotoAdjustment, for photo: URL) { _ = keep([photo: new]) }

    private func keep(_ new: [URL: PhotoAdjustment]) -> Bool {
        do {
            objectWillChange.send()
            try adjustments.set(Dictionary(uniqueKeysWithValues: new.map { ($0.key.path, $0.value) }))
        } catch {
            onProblem(error)
            return false
        }
        changed.send(Array(new.keys))
        onAdjust(Array(new.keys))
        return true
    }

    /// For marks that were given before the photo was copied. There is nothing to undo.
    func set(_ marks: PhotoMarks, for photo: URL) {
        objectWillChange.send()
        do { try store.set([photo.path: marks]) } catch { onProblem(error) }
        changed.send([photo])
        onChange([photo])
    }

    // MARK: Photos that were copied

    /// What is kept for photos counts for their copies too. A copy that has marks of its own keeps them.
    func share(_ copies: [URL: URL]) {
        change(copies.values) {
            try store.share(copies)
            try sketches.share(copies)
            try turns.share(copies)
            try adjustments.share(copies)
        }
    }

    /// For copies that were taken back. Another photo that gets the same name later must not find their marks.
    func forget(copies: [URL]) {
        change(copies) {
            try store.forget(copies: copies)
            try sketches.forget(copies: copies)
            try turns.forget(copies: copies)
            try adjustments.forget(copies: copies)
        }
    }

    private func change(_ photos: some Collection<URL>, _ change: () throws -> Void) {
        guard !photos.isEmpty else { return }
        objectWillChange.send()
        do { try change() } catch { onProblem(error) }
        changed.send(Array(photos))
    }

    // MARK: Folders that move

    /// Marks, drawings, turns and adjustments also count for the photos at another place, where the folder is about to go.
    func copy(from old: URL, to new: URL) throws {
        objectWillChange.send()
        try store.copy(from: old.path, to: new.path)
        try sketches.copy(from: old.path, to: new.path)
        try turns.copy(from: old.path, to: new.path)
        try adjustments.copy(from: old.path, to: new.path)
    }

    /// For a place where the photos no longer are. Steps to undo from before would mark them there, so they go too.
    func forget(_ folder: URL) {
        objectWillChange.send()
        try? store.forget(folder.path)
        try? sketches.forget(folder.path)
        try? turns.forget(folder.path)
        try? adjustments.forget(folder.path)
        undo?.removeAllActions(withTarget: self)
    }

    func tidy() {
        try? store.tidy()
        try? sketches.tidy()
        try? turns.tidy()
        try? adjustments.tidy()
    }
}
