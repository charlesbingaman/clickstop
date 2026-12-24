import CoreGraphics
import Foundation
import Library

/// Keeps the photos around the one on screen unpacked in memory, so that the next key press shows a picture
/// that is already there. Reading and unpacking happen in the background.
@MainActor
final class PhotoLoader {
    enum Size: Hashable, CaseIterable {
        /// For a grid or strip.
        case thumbnail
        /// The preview inside a RAW: a few milliseconds, and good enough while a sharper one is on its way.
        case preview
        /// As sharp as the screen can show the whole photo.
        case screen
        /// Every pixel, for looking closely.
        case full
    }

    private struct Key: Hashable {
        let id: URL
        let size: Size
    }

    private struct Kept {
        let image: CGImage
        let bytes: Int
        var lastUse: Int
    }

    /// The long side of the largest screen in pixels.
    var screenPixels = 3456 {
        didSet { if screenPixels != oldValue { forget { $0 == .screen } } }
    }

    private var kept: [Key: Kept] = [:]
    private var bytes = 0
    private var uses = 0
    private var running: [Key: Task<CGImage?, Never>] = [:]
    /// What to get ready next, most useful first.
    private var plan: [(item: CullItem, size: Size)] = []
    private var planned: Set<Key> = []
    /// Work on the plan. The photo on screen does not wait for it.
    private var busy = 0
    private let workers = max(2, min(ProcessInfo.processInfo.activeProcessorCount / 3, 5))
    /// A sixth of the memory, but no more than 6 GB: about a dozen full-size photos on a Mac with 16 GB.
    private let limit = Int(min(ProcessInfo.processInfo.physicalMemory / 6, 6_000_000_000))
    private static let store = ThumbnailStore()

    init() {
        let store = Self.store
        Task.detached(priority: .background) { store.trim() }
    }

    /// The picture if it is in memory.
    func ready(_ id: URL, _ size: Size) -> CGImage? {
        let key = Key(id: id, size: size)
        guard let image = kept[key]?.image else { return nil }
        uses += 1
        kept[key]?.lastUse = uses
        return image
    }

    /// The sharpest picture in memory for showing the whole photo.
    func best(_ id: URL) -> CGImage? { ready(id, .screen) ?? ready(id, .preview) ?? ready(id, .thumbnail) }

    func load(_ item: CullItem, _ size: Size) async -> CGImage? {
        if let image = ready(item.id, size) { return image }
        return await start(item, size, .userInitiated).value
    }

    /// Replaces what is to be got ready. Work that has begun is finished, as it is short.
    func prepare(_ wishes: [(item: CullItem, size: Size)]) {
        plan = wishes
        planned = Set(wishes.map { Key(id: $0.item.id, size: $0.size) })
        work()
    }

    func forget(_ which: (Size) -> Bool = { _ in true }) {
        for (key, value) in kept where which(key.size) {
            bytes -= value.bytes
            kept[key] = nil
        }
    }

    private func work() {
        while busy < workers, !plan.isEmpty {
            let next = plan.removeFirst(), key = Key(id: next.item.id, size: next.size)
            guard kept[key] == nil, running[key] == nil else { continue }
            busy += 1
            let task = start(next.item, next.size, .utility)
            Task {
                _ = await task.value
                busy -= 1
                work()
            }
        }
    }

    private func start(_ item: CullItem, _ size: Size, _ priority: TaskPriority) -> Task<CGImage?, Never> {
        let key = Key(id: item.id, size: size)
        if let task = running[key] { return task }
        let pixels: Int? = switch size {
        case .thumbnail: 480
        case .preview: 1620
        case .screen: screenPixels
        case .full: nil
        }
        let store = Self.store
        let task = Task.detached(priority: priority) { await Self.open(item, pixels, size == .thumbnail ? store : nil) }
        running[key] = task
        Task {
            let image = await task.value
            running[key] = nil
            if let image { keep(image, for: key) }
        }
        return task
    }

    nonisolated private static func open(_ item: CullItem, _ pixels: Int?, _ store: ThumbnailStore?) async -> CGImage? {
        if let picture = item.picture { return await picture(pixels ?? 20_000) }
        guard !item.record.files.isEmpty else { return nil }
        if let store, let image = store.read(item.record) { return image }
        let image = autoreleasepool { PhotoDecoder.picture(of: item.record.quickest, maxPixels: pixels) }
        if let store, let image { store.write(image, for: item.record) }
        return image
    }

    private func keep(_ image: CGImage, for key: Key) {
        let size = image.bytesPerRow * image.height
        uses += 1
        if let old = kept.updateValue(Kept(image: image, bytes: size, lastUse: uses), forKey: key) { bytes -= old.bytes }
        bytes += size
        guard bytes > limit else { return }
        // What is planned stays as long as anything else can go.
        let order = kept.sorted { (planned.contains($0.key) ? 1 : 0, $0.value.lastUse) < (planned.contains($1.key) ? 1 : 0, $1.value.lastUse) }
        for (old, value) in order where old != key {
            kept[old] = nil
            bytes -= value.bytes
            if bytes <= limit * 9 / 10 { break }
        }
    }
}
