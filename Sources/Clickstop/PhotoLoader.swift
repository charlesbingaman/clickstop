import CoreGraphics
import Foundation
import Library
import LiveTools

/// Keeps the photos around the one on screen unpacked in memory, so that the next key press shows a picture
/// that is already there. Reading and unpacking happen in the background.
@MainActor
final class PhotoLoader {
    enum Size: Hashable, CaseIterable {
        /// The small picture inside a RAW: a few milliseconds, and good enough while a sharper one is on its way.
        case preview
        /// As sharp as the screen can show the whole photo. It comes with the full one.
        case screen
        /// Every pixel, for looking closely.
        case full
    }

    /// The file and not only the photo, because the RAW of a pair often arrives after its JPEG and then takes its place.
    private struct Key: Hashable {
        let file: URL
        let size: Size

        init(_ item: CullItem, _ size: Size) { (file, self.size) = (item.record.shown ?? item.id, size) }
    }

    private struct Kept<Value> {
        let value: Value
        let bytes: Int
        var lastUse: Int
    }

    /// The long side of the largest screen in pixels.
    var screenPixels = 3456 {
        didSet { if screenPixels != oldValue { forget { $0 == .screen } } }
    }

    private var kept: [Key: Kept<Picture>] = [:]
    private var bytes = 0
    private var uses = 0
    private var running: [Key: Task<[Size: Picture], Never>] = [:]
    /// What to get ready next, most useful first.
    private var plan: [(item: CullItem, size: Size)] = []
    private var planned: Set<Key> = []
    /// Work on the plan. The photo on screen does not wait for it.
    private var busy = 0
    /// More at once gain nothing: the hardware opens four together.
    private let workers = 3
    /// A sixth of the memory, but no more than 6 GB. A 45 megapixel photo takes about 80 MB.
    private let limit = Int(min(ProcessInfo.processInfo.physicalMemory / 6, 6_000_000_000))

    private var thumbnails: [URL: Kept<CGImage>] = [:]
    private var adjusted: [URL: (look: PhotoAdjustment, plain: CGImage, image: CGImage)] = [:]
    private var lights: [URL: RawLight?] = [:]
    /// Where the RAWs are whose small pictures were shown.
    private var files: [URL: URL] = [:]
    private var openingThumbnails: [URL: Task<CGImage?, Never>] = [:]
    private static let store = ThumbnailStore()
    nonisolated private static let thumbnailPixels = 480
    /// Each takes 0.6 MB, and as much again once it was on screen. Older ones come back from the disk.
    private static let mostThumbnails = 400

    init() {
        let store = Self.store
        Task.detached(priority: .background) { store.trim() }
    }

    // MARK: Large pictures

    /// The picture if it is in memory.
    func ready(_ item: CullItem, _ size: Size) -> Picture? {
        let key = Key(item, size)
        guard let picture = kept[key]?.value else { return nil }
        uses += 1
        kept[key]?.lastUse = uses
        return picture
    }

    /// The sharpest picture in memory for showing the whole photo.
    func best(_ item: CullItem) -> Picture? { ready(item, .screen) ?? ready(item, .preview) }

    func load(_ item: CullItem, _ size: Size) async -> Picture? {
        if let picture = ready(item, size) { return picture }
        return await start(item, size, .userInitiated).value[size]
    }

    /// Replaces what is to be got ready. Work that has begun is finished, as it is short.
    func prepare(_ wishes: [(item: CullItem, size: Size)]) {
        plan = wishes
        planned = Set(wishes.map { Key($0.item, $0.size) })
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
            let next = plan.removeFirst()
            guard kept[Key(next.item, next.size)] == nil, running[Self.key(next.item, next.size)] == nil else { continue }
            busy += 1
            let task = start(next.item, next.size, .utility)
            Task {
                _ = await task.value
                busy -= 1
                work()
            }
        }
    }

    /// The two large sizes come from opening the photo once.
    private static func key(_ item: CullItem, _ size: Size) -> Key { Key(item, size == .preview ? .preview : .full) }

    private func start(_ item: CullItem, _ size: Size, _ priority: TaskPriority) -> Task<[Size: Picture], Never> {
        let key = Self.key(item, size)
        if let task = running[key] { return task }
        let screen = screenPixels
        let task = Task.detached(priority: priority) { await Self.open(item, key.size, screen) }
        running[key] = task
        Task {
            let pictures = await task.value
            running[key] = nil
            for (size, picture) in pictures { keep(picture, for: Key(item, size)) }
        }
        return task
    }

    nonisolated private static func open(_ item: CullItem, _ size: Size, _ screen: Int) async -> [Size: Picture] {
        let picture: Picture?
        if let own = item.picture {
            picture = await own(size == .preview ? 1620 : 20_000).flatMap(Picture.init)
        } else {
            guard let file = item.record.shown else { return [:] }
            picture = autoreleasepool { PhotoDecoder.surface(of: file, isPreview: size == .preview) }
        }
        guard let picture else { return [:] }
        return size == .preview ? [.preview: picture] : [.full: picture, .screen: picture.shrunk(to: screen) ?? picture]
    }

    private func keep(_ picture: Picture, for key: Key) {
        uses += 1
        let size = picture.bytes
        if let old = kept.updateValue(Kept(value: picture, bytes: size, lastUse: uses), forKey: key) { bytes -= old.bytes }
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

    // MARK: Small pictures

    /// For a grid or strip.
    func thumbnail(_ id: URL) -> CGImage? {
        guard let image = thumbnails[id]?.value else { return nil }
        uses += 1
        thumbnails[id]?.lastUse = uses
        return image
    }

    /// The large picture of an adjusted RAW was made of the RAW itself, so the small one is taken from it.
    func keep(_ image: CGImage, of id: URL, _ look: PhotoAdjustment) {
        guard let plain = thumbnail(id) else { return }
        if adjusted.count >= Self.mostThumbnails { adjusted.removeAll() }
        adjusted[id] = (look, plain, image)
    }

    /// The light of a RAW, for its small picture.
    private func light(of id: URL) -> RawLight? {
        if let known = lights[id] { return known }
        guard let file = files[id] else { return nil }
        let light = RawPhoto.light(of: file)
        lights[id] = .some(light)
        return light
    }

    /// As the photo is adjusted. So few pixels take no time worth mentioning.
    func thumbnail(_ id: URL, _ look: PhotoAdjustment) -> CGImage? {
        guard let plain = thumbnail(id), !look.isEmpty else { return thumbnail(id) }
        if let known = adjusted[id], known.look == look, known.plain === plain { return known.image }
        guard let image = Picture(plain)?.adjusted(look, light: look.balance == nil ? nil : light(of: id)).image else { return plain }
        if adjusted.count >= Self.mostThumbnails { adjusted.removeAll() }
        adjusted[id] = (look, plain, image)
        return image
    }

    func loadThumbnail(_ item: CullItem) async -> CGImage? {
        files[item.id] = item.rawFile
        if let image = thumbnail(item.id) { return image }
        if let task = openingThumbnails[item.id] { return await task.value }
        let store = Self.store
        let task = Task.detached(priority: .utility) { await Self.openThumbnail(item, store) }
        openingThumbnails[item.id] = task
        let image = await task.value
        openingThumbnails[item.id] = nil
        if let image {
            uses += 1
            thumbnails[item.id] = Kept(value: image, bytes: 0, lastUse: uses)
            if thumbnails.count > Self.mostThumbnails {
                for (id, _) in thumbnails.sorted(by: { $0.value.lastUse < $1.value.lastUse }).prefix(Self.mostThumbnails / 5) { thumbnails[id] = nil }
            }
        }
        return image
    }

    nonisolated private static func openThumbnail(_ item: CullItem, _ store: ThumbnailStore) async -> CGImage? {
        if let picture = item.picture { return await picture(thumbnailPixels) }
        guard let file = item.record.shown else { return nil }
        if let image = store.read(item.record) { return image }
        let image = autoreleasepool { PhotoDecoder.picture(of: file, maxPixels: thumbnailPixels) }
        if let image { store.write(image, for: item.record) }
        return image
    }
}
