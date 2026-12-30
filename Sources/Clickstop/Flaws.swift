import Assist
import Foundation
import Library
import Vision
import Words

/// Something on the product that should probably not be there.
struct Flaw: Identifiable, Equatable, Sendable {
    enum Kind: Sendable { case spot, thread, label, lens }

    let id = UUID()
    var kind: Kind
    /// Nil for the whole photo.
    var area: PhotoFacts.Area?
    var words: String

    var symbol: String {
        switch kind {
        case .spot: "smallcircle.filled.circle"
        case .thread: "scribble"
        case .label: "level"
        case .lens: "camera.aperture"
        }
    }
}

/// Looks for dust, lint, stray hairs, a crooked label and a smudged lens. It only points at places.
@MainActor
final class FlawFinder: ObservableObject {
    /// Under the address of the photo. Empty if it looked and found nothing.
    @Published private(set) var found: [URL: [Flaw]] = [:]
    @Published private(set) var busy: Set<URL> = []
    /// What to say where nothing was found.
    private var reasons: [URL: String] = [:]
    private var compared: Set<URL> = []
    /// What was there already when the photo of the set was approved.
    private var approved: (photo: URL, spots: SpotFinder.Result)?
    /// What the photographer has waved away. The same speck in the next photo is no news.
    private var known: [(folder: URL, area: PhotoFacts.Area)] = []
    private var order: [URL] = []

    /// The approved photo of the set that a photo belongs to. What can be seen in it as well is left out.
    var reference: (URL) -> CullItem? = { _ in nil }

    @discardableResult
    func look(at item: CullItem, _ loader: PhotoLoader) async -> [Flaw] {
        guard !busy.contains(item.id) else { return found[item.id] ?? [] }
        busy.insert(item.id)
        defer { busy.remove(item.id) }
        var before: SpotFinder.Result?
        let reference = reference(item.id)
        if let reference, reference.id != item.id {
            if approved?.photo != reference.id, let picture = await loader.load(reference, .full) {
                approved = (reference.id, await Task.detached(priority: .userInitiated) { Self.gray(picture).map { SpotFinder.find(in: $0) } ?? .init() }.value)
            }
            if approved?.photo == reference.id { before = approved?.spots }
        }
        guard let picture = await loader.load(item, .full) else { return [] }
        let all = await Self.find(in: picture, besides: before)
        let folder = item.id.deletingLastPathComponent()
        let flaws = all.flaws.filter { flaw in flaw.area.map { area in !known.contains { $0.folder == folder && $0.area.isAbout(area) } } ?? true }
        found[item.id] = flaws
        if before != nil { compared.insert(item.id) } else { compared.remove(item.id) }
        // Dust cannot be told from the specks of the surface itself.
        reasons[item.id] = before != nil ? reference.map { loc("No new dust or hair since \(OnSet.number($0.name))") }
            : all.isSpeckled ? loc("The surface is speckled. Pick a clean photo, and only new dust is shown.") : nil
        order.append(item.id)
        if order.count > 200 {
            let old = order.removeFirst()
            if !order.contains(old) {
                found[old] = nil
                reasons[old] = nil
                compared.remove(old)
            }
        }
        return flaws
    }

    /// Whether the photo was compared with the approved one, so that everything found in it is new.
    func isCompared(_ photo: URL) -> Bool { compared.contains(photo) }

    func nothing(in photo: URL) -> String { reasons[photo] ?? loc("No dust or hair found") }

    /// It belongs there. It is not mentioned again in this set.
    func dismiss(_ flaw: Flaw, on photo: URL) {
        found[photo]?.removeAll { $0.id == flaw.id }
        if let area = flaw.area { known = known.suffix(300) + [(photo.deletingLastPathComponent(), area)] }
    }

    /// The photo is measured at this long side: half of a 45 megapixel photo, where a hair is still a pixel wide.
    private nonisolated static let pixels = 4096

    nonisolated static func find(in picture: Picture, besides approved: SpotFinder.Result? = nil) async -> (flaws: [Flaw], isSpeckled: Bool) {
        await Task.detached(priority: .userInitiated) { () -> (flaws: [Flaw], isSpeckled: Bool) in
            async let writing = Task.detached(priority: .userInitiated) { Seeing.writing(in: picture) }.value
            async let smudge = smudge(in: picture)
            let subject = Seeing.subject(in: picture)
            let faces = faces(in: picture), people = faces.isEmpty ? [] : Seeing.people(in: picture)
            var flaws: [Flaw] = [], isSpeckled = false
            let text = await writing
            if let tilt = LabelTilt.find(in: text.lines) {
                let areas = text.areas, left = areas.map(\.x).min() ?? 0, top = areas.map(\.y).min() ?? 0
                let right = areas.map { $0.x + $0.width }.max() ?? 1, bottom = areas.map { $0.y + $0.height }.max() ?? 1
                flaws.append(Flaw(kind: .label, area: PhotoFacts.Area(x: left, y: top, width: right - left, height: bottom - top), words: LabelTilt.words(tilt)))
            }
            if await smudge { flaws.append(Flaw(kind: .lens, area: nil, words: loc("The lens may be smudged"))) }
            if let gray = gray(picture) {
                let all = SpotFinder.find(in: gray) { x, y in
                    // Dots and strokes of the writing on a label are no dust.
                    !text.areas.contains { $0.contains(x, y, room: 0.006) }
                }
                isSpeckled = all.isSpeckled
                var onProduct: [Flaw] = [], behind: [Flaw] = []
                for spot in all.places(besides: approved) {
                    let (x, y) = (spot.area.centerX, spot.area.centerY)
                    // Skin is nobody's flaw. On people only loose hairs and threads count, and never in the face.
                    if faces.contains(where: { $0.contains(x, y) }) { continue }
                    if spot.shape == .spot, people.contains(where: { $0.contains(x, y) }) { continue }
                    let isOn = subject?.contains(x, y) ?? false, isNearFace = faces.contains { $0.contains(x, y, room: $0.width) }
                    let name = spot.shape == .spot ? loc("Dust or a speck") : isNearFace ? loc("Loose hair") : loc("Hair or lint")
                    let flaw = Flaw(kind: spot.shape == .spot ? .spot : .thread, area: spot.area, words: isOn || isNearFace ? name : loc("\(name), in the background"))
                    if isOn { onProduct.append(flaw) } else { behind.append(flaw) }
                }
                // What is on the product matters more than what is behind it. The clearest come first already.
                flaws += onProduct + behind
            }
            return (flaws, isSpeckled)
        }.value
    }

    private nonisolated static func gray(_ picture: Picture) -> GrayPicture? {
        picture.gray(maxPixels: pixels) ?? picture.shrunk(to: pixels)?.plain().flatMap { plain in
            // Pictures that the video hardware did not open have no brightness of their own.
            CVPixelBufferLockBaseAddress(plain, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(plain, .readOnly) }
            guard let start = CVPixelBufferGetBaseAddress(plain)?.assumingMemoryBound(to: UInt8.self) else { return nil }
            let (width, height, row) = (CVPixelBufferGetWidth(plain), CVPixelBufferGetHeight(plain), CVPixelBufferGetBytesPerRow(plain))
            var levels = [UInt8](repeating: 0, count: width * height)
            for y in 0..<height {
                for x in 0..<width {
                    let place = y * row + x * 4
                    let blue = Int(start[place]), green = Int(start[place + 1]), red = Int(start[place + 2])
                    let sum: Int = 18 * blue + 183 * green + 54 * red
                    levels[y * width + x] = UInt8(sum / 255)
                }
            }
            return GrayPicture(width: width, height: height, levels: levels)
        }
    }

    private nonisolated static func faces(in picture: Picture) -> [PhotoFacts.Area] {
        guard let small = picture.shrunk(to: 1024) else { return [] }
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cvPixelBuffer: small.buffer).perform([request])
        return (request.results ?? []).filter { $0.confidence > 0.6 }.map { Seeing.area($0.boundingBox, room: 0.15) }
    }

    /// Fingerprints on the front of the lens make the whole photo hazy.
    private nonisolated static func smudge(in picture: Picture) async -> Bool {
        guard #available(macOS 26, *), let small = picture.shrunk(to: 1600) else { return false }
        let request = DetectLensSmudgeRequest()
        guard let found = try? await request.perform(on: small.buffer) else { return false }
        return found.confidence > 0.85
    }
}

extension PhotoFacts.Area {
    /// - Parameter room: how far outside still counts, in parts of the photo.
    func contains(_ x: Double, _ y: Double, room: Double = 0) -> Bool {
        x >= self.x - room && y >= self.y - room && x <= self.x + width + room && y <= self.y + height + room
    }

    /// The same speck in another photo of the set, also after a small bump.
    func isAbout(_ other: PhotoFacts.Area) -> Bool {
        hypot(centerX - other.centerX, centerY - other.centerY) < 0.008 && max(width, other.width) < 3 * min(width, other.width) + 0.004
    }
}
