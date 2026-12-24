import AppKit
import Cameras
import Combine
import Ingest
import Library
import Shoots
import SwiftUI

/// Judging photos while they are still on the card. Rejected photos are left out of the import, and
/// every other mark goes to the copy. Nothing on the card changes.
@MainActor
final class CardCull: ObservableObject {
    /// These marks last until the app quits, apart from those of photos on the Mac.
    let marks = MarkBook(file: FileManager.default.temporaryDirectory.appendingPathComponent("Detent card marks \(UUID().uuidString).json"))
    let desk: PhotoDesk
    @Published private(set) var isOpen = false

    /// Told which photos of the card are to be left out, and which are wanted after all.
    var onReject: (_ rejected: Set<UInt32>, _ wanted: Set<UInt32>) -> Void = { _, _ in }
    /// Told which photos have other marks now.
    var onMark: ([URL]) -> Void = { _ in }

    /// Which photo has which address, of the card that is open.
    private var shots: [URL: UInt32] = [:]
    private var rejected: Set<URL> = []
    private var addresses: [Photo: URL] = [:]
    private var used: Set<URL> = []
    private var starred: Set<URL> = []
    private var learning: Task<Void, Never>?
    private var counting: AnyCancellable?

    /// Tells photos apart, also those of two cards. Cameras use the same names again.
    private struct Photo: Hashable {
        let name: String, taken: Date, size: Int
    }

    init() {
        desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        desk.isOnCard = true
        marks.onChange = { [weak self] photos in self?.changed(photos) }
        marks.onUndo = { [weak self] photos, text in self?.desk.returnTo(photos, saying: text) }
        // The desk counts a moment after a mark. The window's title and "Keep Only Picks" wait for that.
        counting = desk.$tally.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// Where the marks of a photo are kept. Photos next to each other share a folder, as the groups expect.
    func address(of shot: CardShot) -> URL {
        let photo = Photo(name: shot.name, taken: shot.taken, size: shot.files[0].size)
        if let known = addresses[photo] { return known }
        var card = 1
        while used.contains(Self.address(shot.name, card)) { card += 1 }
        let new = Self.address(shot.name, card)
        addresses[photo] = new
        used.insert(new)
        return new
    }

    private static func address(_ name: String, _ card: Int) -> URL { URL(fileURLWithPath: "/card/\(card)/\(name)", isDirectory: false) }

    func marks(of shot: CardShot) -> PhotoMarks { marks[address(of: shot)] }
    /// Whether the camera's own stars for a photo are in the marks already.
    func knowsStars(of shot: CardShot) -> Bool { starred.contains(address(of: shot)) }

    /// Takes over stars that were given on the camera. A rating given here counts more.
    func adopt(_ stars: Int, of shot: CardShot) {
        let photo = address(of: shot)
        guard starred.insert(photo).inserted, stars > 0, marks[photo].stars == 0 else { return }
        var new = marks[photo]
        new.stars = stars
        marks.set(new, for: photo)
    }

    func rejected(among shots: [CardShot]) -> Set<UInt32> { Set(shots.filter { marks(of: $0).flag == .reject }.map(\.id)) }

    /// - Parameter shots: in the order of the screen.
    func open(_ shots: [CardShot], at shot: CardShot, from source: any PhotoSource) {
        fill(shots, from: source)
        isOpen = true
        desk.show(address(of: shot))
    }

    func fill(_ shots: [CardShot], from source: any PhotoSource) {
        self.shots = Dictionary(shots.map { (address(of: $0), $0.id) }) { first, _ in first }
        let pictures = CardPictures(source)
        desk.fill(shots.map { item($0, pictures) })
        learn()
    }

    /// Focus points, exposure and exact times, for photos that the Mac can read by itself.
    private func learn() {
        learning?.cancel()
        let records = desk.items.map(\.record).filter { !$0.files.isEmpty }
        learning = Task {
            for start in stride(from: 0, to: records.count, by: 200) {
                let some = Array(records[start..<min(start + 200, records.count)])
                let facts = await LibraryModel.facts(of: some)
                guard !Task.isCancelled else { return }
                desk.update(some.compactMap { record in
                    guard let new = facts[record.id], new.taken != nil else { return nil }
                    var record = record
                    record.facts = new
                    return record
                })
            }
        }
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        learning?.cancel()
        desk.close()
        desk.fill([])
    }

    /// The photo on show.
    var current: UInt32? { desk.current.flatMap { shots[$0.id] } }

    private func item(_ shot: CardShot, _ pictures: CardPictures) -> CullItem {
        let urls = shot.files.compactMap(\.url)
        var facts = PhotoFacts()
        facts.taken = shot.taken
        let record = PhotoRecord(id: address(of: shot), files: urls, size: shot.size, modified: shot.taken, facts: facts)
        // The Mac opens a photo on a card in a reader like any other.
        if !shot.isMovie, urls.count == shot.files.count { return CullItem(record) }
        return CullItem(record) { await pictures.picture(of: shot, maxPixels: $0) }
    }

    private func changed(_ photos: [URL]) {
        desk.count()
        let new = Set(photos.filter { marks[$0].flag == .reject }).subtracting(rejected)
        // A photo that was left out by hand stays out when it gets a star, but not when it is picked.
        let wanted = Set(photos.filter { marks[$0].flag == .pick || (rejected.contains($0) && marks[$0].flag == nil) })
        rejected = rejected.union(new).subtracting(wanted)
        if !new.isEmpty || !wanted.isEmpty { onReject(Set(new.compactMap { shots[$0] }), Set(wanted.compactMap { shots[$0] })) }
        onMark(photos)
    }
}

/// Reads the large pictures of photos that only the camera can reach, each one once.
private actor CardPictures {
    private typealias Large = (jpeg: Data, orientation: UInt32?)

    private let source: any PhotoSource
    private var reading: [UInt32: Task<Large?, Never>] = [:]
    /// Oldest first.
    private var kept: [(id: UInt32, large: Large)] = []

    init(_ source: any PhotoSource) { self.source = source }

    func picture(of shot: CardShot, maxPixels: Int) async -> CGImage? {
        if maxPixels <= 480 || shot.isMovie { return await ImportModel.thumbnail(of: shot.files[0], from: source) }
        // A RAW gives its picture without being read whole, so over a cable it comes sooner than the JPEG.
        let file = shot.files.first { PhotoKinds.isRaw(URL(fileURLWithPath: $0.name)) } ?? shot.files[0]
        guard let large = await large(of: file) else { return nil }
        return await Task.detached { ImportModel.picture(large.jpeg, orientation: large.orientation, maxPixels: maxPixels) }.value
    }

    private func large(of file: CardFile) async -> Large? {
        if let ready = kept.first(where: { $0.id == file.id }) { return ready.large }
        if let task = reading[file.id] { return await task.value }
        let source = source
        let task = Task { try? await source.preview(of: file) }
        reading[file.id] = task
        let large = await task.value
        reading[file.id] = nil
        if let large {
            kept.append((file.id, large))
            while kept.count > 1, kept.reduce(0, { $0 + $1.large.jpeg.count }) > 300_000_000 { kept.removeFirst() }
        }
        return large
    }
}

/// The culling view of the library, on the card.
struct CardCullView: View {
    @ObservedObject var importer: ImportModel
    @ObservedObject var cull: CardCull
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings

    private var choices: CullChoices { settings.choices.cull }
    /// Finding faces and checking focus reads every photo whole. Over a cable that would hold up everything else.
    private var canCheck: Bool { importer.source?.photos.isFast == true }

    var body: some View {
        let isOut = cull.current.map(importer.choices.excluded.contains) ?? false
        HStack(spacing: Theme.gap) {
            VStack(spacing: Theme.gap) {
                PhotoStage(desk: desk, marks: cull.marks, settings: settings, place: .culling, note: isOut ? "Left out" : nil)
                HStack(spacing: 10) {
                    if !settings.choices.markSets(in: .culling).isEmpty {
                        MarkSwitches(desk: desk, settings: settings, place: .culling, height: Filmstrip.culling)
                    }
                    Filmstrip(desk: desk, settings: settings, place: .culling, height: Filmstrip.culling).equatable()
                }
                .frame(height: Filmstrip.culling)
            }
            if PhotoColumn.isShown(choices, hasCloseUps: canCheck) { PhotoColumn(desk: desk, settings: settings, hasCloseUps: canCheck).frame(width: PhotoColumn.width) }
        }
        .padding(Theme.gap)
        .onAppear(perform: follow)
        .onDisappear { desk.looksForFaces = false }
        .onChange(of: choices) { follow() }
        .onChange(of: canCheck) { follow() }
    }

    private func follow() {
        desk.follow(choices)
        if !canCheck { desk.looksForProblems = false }
        desk.looksForFaces = canCheck && choices.showsCloseUps
        if let screen = NSScreen.main { desk.loader.screenPixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor) }
    }
}

/// The same keys as in the library.
@MainActor
final class CardCullKeys {
    private let zones = MarkKeys()

    func press(_ event: NSEvent, _ desk: PhotoDesk, _ settings: ScreenSettings, close: () -> Void) -> Bool {
        if zones.pressZone(event, desk, settings.choices) { return true }
        switch event.keyCode {
        case 123: desk.next(-1) // left
        case 124: desk.next(1) // right
        case 126: desk.nextGroup(-1) // up
        case 125: desk.nextGroup(1) // down
        case 49: if !event.isARepeat { desk.toggleZoom() } // space
        case 53: if settings.isPlacingPoint { settings.isPlacingPoint = false } else if !desk.stepBack() { close() } // escape
        default:
            if zones.pressSwitch(event, desk, settings.choices, .culling) || CullKeys.judge(event, desk) { return true }
            if CullKeys.assist(event, desk, settings, .culling) { return true }
            switch MarkKeys.name(event) {
            case "N": desk.nextUnrated()
            case "G", "V": close()
            case "F": if !event.isARepeat { settings.choices.cull.showsCloseUps.toggle() }
            default: return false
            }
        }
        return true
    }

    func release(_ event: NSEvent, _ desk: PhotoDesk) -> Bool { zones.release(event, desk) }
}
