import Assist
import Foundation
import Library
import Shoots

/// Learns from the photographer's own marks which photo of a group they would pick. It keeps numbers and no pictures,
/// on this Mac only, and all it does is suggest.
@MainActor
final class TasteKeeper: ObservableObject {
    @Published var isOn: Bool {
        didSet {
            guard isOn != oldValue else { return }
            Storage.defaults.set(!isOn, forKey: "ignoresTaste")
            onChange()
        }
    }
    @Published private(set) var taste = Taste.usual { didSet { onChange() } }
    /// Groups of past shoots that were looked at, out of all.
    @Published private(set) var progress: (done: Int, all: Int)?
    var onChange: () -> Void = {}

    /// What suggestions go by: the learned taste once it does better than the usual rules, and those until then.
    var current: Taste { isLearned ? taste : .usual }
    var isLearned: Bool { isOn && taste.isBetter }

    private var book = TasteBook()
    /// Nil keeps nothing.
    private let file: URL?
    private var marked: Set<URL> = []
    /// What was learned before is read first. Otherwise a photo marked right after the start would replace it.
    private var loading: Task<Void, Never>?
    private var noticing: Task<Void, Never>?
    private var learning: Task<Void, Never>?
    private var studying: Task<Void, Never>?

    init(file: URL?) {
        self.file = file
        isOn = !Storage.defaults.bool(forKey: "ignoresTaste")
        guard let file else { return }
        loading = Task {
            let kept = await Task.detached(priority: .utility) { () -> (TasteBook, Taste)? in
                guard let data = try? Data(contentsOf: file), let book = try? JSONDecoder().decode(TasteBook.self, from: data) else { return nil }
                return (book, Taste(learningFrom: book))
            }.value
            guard !Task.isCancelled, let kept else { return }
            (book, taste) = kept
        }
    }

    /// Call when photos were marked. Waits until the keys rest, because a group is often judged in several steps.
    func noticed(_ photos: [URL], on desks: [PhotoDesk], marks: MarkBook) {
        marked.formUnion(photos)
        noticing?.cancel()
        noticing = Task {
            try? await Task.sleep(for: .seconds(2))
            await loading?.value
            guard !Task.isCancelled else { return }
            var isNew = false, seen: Set<URL> = []
            for photo in marked where !seen.contains(photo) {
                for desk in desks {
                    let group = desk.group(of: photo)
                    guard group.count > 1 else { continue }
                    seen.formUnion(group.map(\.id))
                    if note(group, desk.checks, marks) { isNew = true }
                    break
                }
            }
            marked = []
            if isNew { learn() }
        }
    }

    private func note(_ group: [CullItem], _ checks: [URL: PhotoCheck], _ marks: MarkBook) -> Bool {
        // The name stays the same whichever way the photos are sorted.
        guard let name = group.map(\.id.path).min() else { return false }
        let traits = Traits.of(group, checks), known = group.indices.filter { checks[group[$0].id] != nil }
        guard known.count > 1, known.count * 2 > group.count else { return false }
        return book.note(TasteLesson(photos: known.map { traits[$0] }, liking: known.map { Self.liking(marks[group[$0].id]) }), of: name)
    }

    private static func liking(_ marks: PhotoMarks) -> Int {
        marks.flag == .reject ? -1 : marks.stars + (marks.flag == .pick ? 3 : 0)
    }

    private func learn() {
        learning?.cancel()
        let book = book, file = file
        learning = Task {
            let new = await Task.detached(priority: .utility) { () -> Taste in
                if let file, let data = try? JSONEncoder().encode(book) {
                    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? data.write(to: file, options: .atomic)
                }
                return Taste(learningFrom: book)
            }.value
            if !Task.isCancelled { taste = new }
        }
    }

    // MARK: Past shoots

    /// Looks at every group in which one photo was marked better than another. Photos that were never looked at closely are opened for it.
    func study(_ shoots: [[PhotoRecord]], pause: Double?, checks: [URL: PhotoCheck], marks: MarkBook, found: @escaping (PhotoCheck, CullItem) -> Void) {
        guard studying == nil else { return }
        let groups = shoots.flatMap { records -> [[CullItem]] in
            PhotoGroups(records, pause: pause ?? 1).groups.filter { $0.count > 1 && Set(records[$0].map { Self.liking(marks[$0.id]) }).count > 1 }.map { records[$0].map { CullItem($0) } }
        }
        progress = (0, groups.count)
        studying = Task(priority: .utility) {
            await loading?.value
            var checks = checks
            for (index, group) in groups.enumerated() {
                for item in group where checks[item.id] == nil {
                    guard !Task.isCancelled else { return }
                    guard let check = await Task.detached(priority: .utility, operation: { await PhotoChecker.check(item, nil) }).value else { continue }
                    checks[item.id] = check
                    found(check, item)
                }
                guard !Task.isCancelled else { return }
                _ = note(group, checks, marks)
                progress = (index + 1, groups.count)
            }
            learn()
            (progress, studying) = (nil, nil)
        }
    }

    func stopStudying() {
        studying?.cancel()
        (progress, studying) = (nil, nil)
        learn()
    }

    func forget() {
        if studying != nil { stopStudying() }
        loading?.cancel()
        loading = nil
        book = TasteBook()
        learn()
    }
}

extension Traits {
    /// What is known of the photos of a group. Those that were not looked at yet have no traits.
    static func of(_ group: [CullItem], _ checks: [URL: PhotoCheck]) -> [Traits] {
        let isBackward = (group.first?.record.date ?? .distantPast) > (group.last?.record.date ?? .distantPast), last = Double(max(group.count - 1, 1))
        return group.enumerated().map { index, item in
            checks[item.id].map { Traits($0, order: isBackward ? 1 - Double(index) / last : Double(index) / last) } ?? Traits()
        }
    }
}
