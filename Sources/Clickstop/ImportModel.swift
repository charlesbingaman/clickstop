import AppKit
import AVFoundation
import Cameras
import Combine
import CoreImage
import ImageIO
import Ingest
import Library
import Shoots
import Words

/// Where photos can be imported from.
struct ImportSource: Identifiable {
    enum Kind { case camera, card, folder }

    let id: String
    let name: String
    let kind: Kind
    let photos: any PhotoSource
    /// The demo camera's photos must not count as copied from a real one.
    var isDemo = false

    var symbol: String {
        switch kind {
        case .camera: return "camera"
        case .card: return "sdcard"
        case .folder: return "folder"
        }
    }
}

/// Copies photos that are already on a camera, a memory card or in a folder into shoots. It
/// only ever reads from there.
@MainActor
final class ImportModel: ObservableObject {
    enum Phase: Equatable {
        case noSource, reading, ready, copying
        case failed(String)
    }

    struct Progress {
        var files = 0, bytes = 0
        var allFiles = 0, allBytes = 0
        /// Bytes per second since the start.
        var speed = 0.0
        var secondsLeft: Double? { speed > 0 ? Double(allBytes - bytes) / speed : nil }
    }

    /// What the last import did, kept until the next one.
    struct Summary {
        var photos = 0
        var movies = 0
        /// Files that have a second copy.
        var secondCopies = 0
        /// A second copy on the same drive is no help when that drive fails.
        var isOnTwoDrives = false
        var folders: [URL] = []
        var seconds = 0.0
        var bytes = 0
        var problems: [String] = []
        /// Photos that were chosen but not reached, because it was stopped or the camera left.
        var left = 0
        /// Photos that were left out by hand.
        var leftOut: [CardShot] = []
    }

    /// What was chosen for one card. Kept while the cable is out, so that the import can go on.
    struct Choices: Equatable {
        /// Typed names, by shoot.
        var names: [UInt32: String] = [:]
        /// Single photos that were clicked away.
        var excluded: Set<UInt32> = []
        var chosen: [UInt32: Bool] = [:]
        var joined: Set<UInt32> = []
        var split: Set<UInt32> = []
    }

    /// How long a break has to be to start a new shoot. The last choice looks at the day only.
    static let pauses: [TimeInterval?] = [900, 1800, 3600, 7200, 3 * 3600, 4 * 3600, 6 * 3600, nil]

    @Published private(set) var phase = Phase.noSource
    @Published private(set) var progress = Progress()
    @Published private(set) var summary: Summary?
    @Published private(set) var sources: [ImportSource] = []
    @Published private(set) var source: ImportSource?
    /// Cards in a reader that the sandbox keeps closed until someone chooses them.
    @Published private(set) var closedCards: [URL] = []
    /// Up to when photos were taken that may be imported, after the trial. Nil if there is no limit.
    var limit: (_ isDemo: Bool) -> Date? = { _ in nil }
    /// How many photos and movies on the card are later than that.
    @Published private(set) var lockedCount = 0
    /// The camera that is connected and does not show its card.
    @Published var cardlessCamera: String?
    /// An import ended behind the shooting screen and left photos on the card.
    @Published private(set) var needsLook = false
    @Published private(set) var movies = 0
    /// Oldest first.
    @Published private(set) var shoots: [CardShoot] = []
    @Published private(set) var advice: [UInt32: Advice] = [:]
    @Published private(set) var pauseIndex: Int
    @Published var choices = Choices()
    /// Where photos go and how they are named. Its name and day are not used.
    @Published var options: Shoot
    @Published var includesMovies: Bool { didSet { Storage.defaults.set(includesMovies, forKey: Self.moviesKey); list() } }
    /// A folder on another drive that gets a copy of everything.
    @Published var secondRoot: URL? { didSet { Storage.defaults.set(secondRoot?.path, forKey: Self.secondKey) } }
    @Published var ejects: Bool { didSet { Storage.defaults.set(ejects, forKey: Self.ejectKey) } }
    @Published private(set) var problem: String?
    /// Whether the plan, the progress and the result are beside the photos.
    @Published var showsInspector = true
    @Published var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            if isOpen {
                if phase != .copying, !needsLook { summary = nil }
                needsLook = false
                followLastShoot()
                read()
            }
            updateDock()
            onOpen(isOpen)
        }
    }

    /// The choices of the last shoot. They are used here until one is changed here, so that an
    /// import that was stopped goes on in the same folder.
    private var offered: Shoot
    private func followLastShoot() {
        let new = book.draft(sendsToLightroom: lightroom.isInstalled)
        if phase != .copying {
            if options == offered {
                options = new
            } else if options.notes?.credit == offered.notes?.credit {
                options.notes = (options.notes ?? PhotoNotes()).credited(to: new.notes)
            }
        }
        offered = new
    }

    /// The year in the copyright line that is shown. Each shoot gets the year of its own day.
    var year: String { String((shoots.last?.day ?? Shoot.day(of: Date())).prefix(4)) }

    /// Changes what is written into the photos. The photographer and copyright then stay for every shoot.
    func describe(_ notes: PhotoNotes?) {
        options.notes = notes
        book.keepCredit(of: notes)
        offered.notes = notes?.credit
    }

    var onOpen: (Bool) -> Void = { _ in }
    var onCopied: (Shoot) -> Void = { _ in }
    /// Called with each photo as soon as its copy is safe.
    var onSaved: (URL, Shoot) -> Void = { _, _ in }
    /// Called with the name and size of a file on a card whose copy is safe.
    var onHere: (String, Int) -> Void = { _, _ in }
    var isCopying: Bool { phase == .copying }
    /// Told the marks that a photo got on the card, once its copy is safe, and which it was given before.
    var onMarked: (_ marks: PhotoMarks, _ before: PhotoMarks?, _ copy: URL) -> Void = { _, _, _ in }
    let cull = CardCull()
    /// Photos that were rejected, or taken back in, while an import was running.
    private var late: (rejected: Set<UInt32>, wanted: Set<UInt32>) = ([], [])
    /// The copies made since the app started, by the address of the photo on the card. Later marks go to them too.
    private var copies: [URL: (marks: PhotoMarks, files: [(url: URL, isInLightroom: Bool)])] = [:]
    /// Opens what was imported for culling.
    var onCull: () -> Void = {}
    /// Whether there is something to judge yet. The rest can go on being copied.
    var canCull: Bool { phase == .copying ? progress.files > 0 : (summary?.photos ?? 0) > 0 }

    func cullImported() {
        guard canCull else { return }
        isOpen = false
        onCull()
    }

    let lightroom: LightroomLink
    private let book: ShootBook
    /// The folder names on the screen follow the way they are set.
    private var bookChanges: AnyCancellable?
    /// Called with every photo on a camera's card each time it was read.
    var onListed: ([CardFile]) -> Void = { _ in }
    /// The file name of the last photo on the camera's card, which tells the number of the next one.
    @Published private(set) var newestOnCamera: String?
    /// The camera the photos were taken with, for a folder that is named after it.
    private var cardCamera: String?
    private var log = CopyLog(file: ImportModel.logFile)
    private let demoLogFile = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
    /// Everything on the card, and the part of it that is offered.
    private var files: [CardFile] = []
    private var shots: [CardShot] = []
    /// Movies that are not offered, because movies are turned off.
    private var hidden: [CardShot] = []
    private var kept: [String: (choices: Choices, shots: [CardShot])] = [:]
    /// The source whose import was cut off and goes on by itself when it is back.
    private var interrupted: String?
    /// Names that were given out for photos that then did not arrive, by source and file. Using
    /// them again keeps the numbers without gaps.
    private var promised: [String: [UInt32: Place]] = [:]
    private var volumes: [NSObjectProtocol] = []
    /// Files that were copied before.
    private var copied: Set<UInt32> = []
    /// Those of them that are no longer where they were put. They may have been moved, or deleted on purpose, so they
    /// are not suggested, but nothing may say that they are on the Mac.
    private var gone: Set<UInt32> = []
    /// Files whose copies were checked during the import that is under way.
    private var safe: Set<UInt32> = []
    private var suggestedNames: [UInt32: String] = [:]
    /// Shoots that already have a folder on the Mac, by day.
    private var existing: [String: [String]] = [:]
    /// The shoots of each day before any were joined.
    private var parts: [String: [UInt32]] = [:]
    private var thumbnails: [UInt32: CGImage] = [:]
    private var reading: Task<Void, Never>?
    private var findingStars: Task<Void, Never>?
    /// How many photos are still to be looked at for stars that were given on the camera.
    @Published private(set) var starsToFind = 0
    /// How many there were when the search began.
    private(set) var starsInAll = 0
    /// An import came first. The photos that stay on the card are looked at after it.
    private var hasStarsLeft = false
    private var copying: Task<Void, Never>?

    private static let pauseKey = "importPause"
    private static let moviesKey = "importMovies"
    private static let secondKey = "importSecondRoot"
    private static let ejectKey = "importEjects"
    private static let logFile = Storage.folder.appendingPathComponent("Copied photos.txt")

    init(shoots: ShootBook, lightroom: LightroomLink) {
        book = shoots
        self.lightroom = lightroom
        offered = shoots.draft(sendsToLightroom: lightroom.isInstalled)
        options = offered
        let saved = Storage.defaults.object(forKey: Self.pauseKey) as? Int
        pauseIndex = saved.flatMap { Self.pauses.indices.contains($0) ? $0 : nil } ?? 3
        includesMovies = Storage.defaults.object(forKey: Self.moviesKey) as? Bool ?? true
        ejects = Storage.defaults.bool(forKey: Self.ejectKey)
        secondRoot = Storage.defaults.string(forKey: Self.secondKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
        bookChanges = shoots.objectWillChange.sink { [weak self] in
            guard let self, isOpen, phase != .copying else { return }
            objectWillChange.send()
        }
        cull.onReject = { [weak self] rejected, wanted in
            guard let self else { return }
            // An import that is under way copies what was chosen when it began. What it leaves behind goes by the marks again.
            guard phase != .copying else {
                late = (late.rejected.union(rejected).subtracting(wanted), late.wanted.union(wanted).subtracting(rejected))
                return
            }
            choices.excluded = choices.excluded.union(rejected).subtracting(wanted)
        }
        cull.onMark = { [weak self] photos in
            guard let self else { return }
            for photo in photos {
                guard let known = copies[photo], known.marks != cull.marks[photo] else { continue }
                copies[photo]?.marks = cull.marks[photo]
                for file in known.files { pass(cull.marks[photo], before: known.marks, to: file.url, isInLightroom: file.isInLightroom) }
            }
        }
    }

    var sourceName: String { source?.name ?? loc("No Camera or Card") }

    // MARK: Where from

    /// Notices memory cards in a reader.
    func watchCards() {
        guard volumes.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        volumes = [
            center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
                guard let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                MainActor.assumeIsolated { self?.addCard(volume, isNew: true) }
            },
            center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] note in
                guard let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                MainActor.assumeIsolated {
                    self?.closedCards.removeAll { $0.path == volume.path }
                    self?.remove("card:" + volume.path)
                }
            },
        ]
        for volume in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? [] {
            addCard(volume, isNew: false)
        }
    }

    private func addCard(_ volume: URL, isNew: Bool) {
        // Only drives that can be taken out are looked into.
        let keys: Set<URLResourceKey> = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeLocalizedNameKey]
        guard volume.path != "/", let values = try? volume.resourceValues(forKeys: keys),
              values.volumeIsRemovable == true || values.volumeIsEjectable == true || values.volumeIsInternal == false else { return }
        let source = ImportSource(id: "card:" + volume.path, name: values.volumeLocalizedName ?? volume.lastPathComponent, kind: .card,
                                  photos: CardFolder(root: volume))
        guard Sandbox.isOn else {
            if CardFolder.isCard(volume) { show(source, isNew: isNew) }
            return
        }
        Task {
            // The sandbox may show that there are folders, but what is in them only after the card was chosen once. macOS can ask
            // about removable volumes here, and the window must not wait for the answer.
            let isReadable = await Task.detached {
                let photos = volume.appendingPathComponent("DCIM", isDirectory: true)
                return (try? FileManager.default.contentsOfDirectory(atPath: (CardFolder.isCard(volume) ? photos : volume).path)) != nil
            }.value
            if isReadable, CardFolder.isCard(volume) {
                show(source, isNew: isNew)
            } else if !isReadable, values.volumeIsRemovable == true, !closedCards.contains(volume) {
                closedCards.append(volume)
                if isNew, CardFolder.isCard(volume), phase != .copying, !book.isChoosing { isOpen = true }
            }
        }
    }

    private func show(_ card: ImportSource, isNew: Bool) {
        add(card)
        // Someone who puts a card into the Mac wants its photos.
        if isNew, phase != .copying, !book.isChoosing { isOpen = true }
    }

    func connect(_ session: any RemoteCamera, camera: String, isDemo: Bool) {
        add(ImportSource(id: "camera:" + camera, name: camera, kind: .camera, photos: session, isDemo: isDemo))
    }

    func disconnect() {
        if let camera = sources.first(where: { $0.kind == .camera }) { remove(camera.id) }
    }

    /// Asks to read a card, which the sandbox wants once for each.
    func openCard(_ volume: URL) {
        guard let folder = Self.pickFolder(from: volume, message: loc("Choose \(volume.lastPathComponent) to let Clickstop read this card. It asks once for each card.")) else { return }
        guard folder.standardizedFileURL.path == volume.standardizedFileURL.path else { return openFolder(folder) }
        closedCards.removeAll { $0 == volume }
        guard CardFolder.isCard(volume) else { return openFolder(volume) }
        addCard(volume, isNew: true)
    }

    func chooseFolder() {
        guard let folder = Self.pickFolder(from: nil, message: loc("Choose a folder with photos from a camera.")) else { return }
        openFolder(folder)
    }

    func openFolder(_ folder: URL, isDemo: Bool = false) {
        add(ImportSource(id: "folder:" + folder.path, name: folder.lastPathComponent, kind: .folder, photos: CardFolder(root: folder), isDemo: isDemo))
        isOpen = true
    }

    private func add(_ new: ImportSource) {
        sources.removeAll { $0.id == new.id }
        sources.append(new)
        // A camera that wakes up must not push aside the card that is being looked at.
        let isBusy = phase == .copying || (isOpen && new.kind == .camera && source != nil && source?.id != new.id)
        if !isBusy { choose(new.id) } else if new.kind == .camera {
            // Photos taken while the cable was out are still looked for.
            Task { if let card = try? await Self.contents(of: new.photos) {
                newestOnCamera = card.photos.last?.name
                onListed(card.photos)
            } }
        }
    }

    private func remove(_ id: String) {
        sources.removeAll { $0.id == id }
        guard source?.id == id else { return }
        // The copying notices by itself that nothing arrives any more, and then ends.
        if phase == .copying { source = nil; copying?.cancel() } else { choose(sources.last?.id) }
    }

    func choose(_ id: String?) {
        guard phase != .copying else { return }
        reading?.cancel()
        stopFindingStars()
        keep()
        source = sources.first { $0.id == id }
        (files, shots, hidden, thumbnails, choices) = ([], [], [], [:], Choices())
        lockedCount = 0
        undo?.removeAllActions(withTarget: self)
        phase = .noSource
        log = CopyLog(file: source?.isDemo == true ? demoLogFile : Self.logFile)
        list()
        read()
    }

    private func keep() {
        if let source, !shots.isEmpty { kept[source.id] = (choices, shots) }
    }

    /// Another card can hold other photos under the same numbers. Photos that were deleted in the
    /// camera meanwhile are no reason to start over.
    /// - Returns: whether nothing was chosen yet.
    private func restoreChoices() -> Bool {
        guard let source, let before = kept.removeValue(forKey: source.id) else { return true }
        let now = Dictionary(uniqueKeysWithValues: files.map { ($0.id, $0) })
        let known = before.shots.flatMap(\.files).compactMap { old in now[old.id].map { (old: old, new: $0) } }
        if !known.isEmpty, known.allSatisfy({ $0.old.name == $0.new.name && $0.old.size == $0.new.size && $0.old.taken == $0.new.taken }) {
            choices = before.choices
        } else {
            (interrupted, choices) = (nil, Choices())
            promised[source.id] = nil
            thumbnails = [:]
            undo?.removeAllActions(withTarget: self)
            return true
        }
        return false
    }

    // MARK: Reading the card

    func read() {
        guard let source, phase != .copying else { return }
        reading?.cancel()
        if files.isEmpty { phase = .reading }
        reading = Task {
            do {
                let contents = try await Self.contents(of: source.photos)
                let camera = source.kind == .camera ? source.name : await Self.camera(of: contents.photos.last)
                let unknown = contents.files.filter { !$0.isMovie && log.status(of: $0) == .new }
                let found = await Self.find(unknown, in: placesToLook)
                guard !Task.isCancelled, phase != .copying else { return }
                elsewhere = found
                cardCamera = camera
                keep()
                let limit = limit(source.isDemo), locked = limit.map { limit in contents.files.filter { $0.taken > limit } } ?? []
                lockedCount = CardShot.shots(from: locked).count
                files = limit.map { limit in contents.files.filter { $0.taken <= limit } } ?? contents.files
                movies = files.count(where: \.isMovie)
                phase = .ready
                if source.kind == .camera {
                    newestOnCamera = contents.photos.last?.name
                    onListed(contents.photos)
                }
                let isNew = restoreChoices()
                list()
                // The same card can have been culled before another one was in the reader.
                if isNew { choices.excluded = cull.rejected(among: shots) }
                // Over a cable this takes seconds, in which the pictures would wait.
                if source.photos.isFast { findStars() }
                if interrupted == source.id {
                    interrupted = nil
                    start()
                }
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, phase != .copying else { return }
                phase = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: Stars from the camera

    /// Photos with stars that are not on the Mac yet.
    var rated: [CardShot] { shots.filter { !wasCopied($0) && cull.marks(of: $0).stars > 0 } }
    var canFindStars: Bool { starsToFind == 0 && phase == .ready && shots.contains { !$0.isMovie && !cull.knowsStars(of: $0) } }
    /// Every photo that is only on the card was looked at, and none has stars.
    var hasNoStars: Bool {
        let photos = shots.filter { !$0.isMovie && !wasCopied($0) }
        return starsToFind == 0 && !photos.isEmpty && photos.allSatisfy { cull.knowsStars(of: $0) && cull.marks(of: $0).stars == 0 }
    }

    func findStars() {
        findingStars?.cancel()
        let waiting = shots.filter { !$0.isMovie && !cull.knowsStars(of: $0) }
        starsInAll = waiting.count
        starsToFind = waiting.count
        guard let source, !waiting.isEmpty else { return }
        // Over a cable one photo can take as long as a hundred from a card, and the bar must move.
        let step = source.photos.isFast ? 60 : 4
        findingStars = Task {
            for start in stride(from: 0, to: waiting.count, by: step) {
                let some = Array(waiting[start..<min(start + step, waiting.count)])
                let found = await Self.stars(of: some, from: source.photos)
                guard !Task.isCancelled else { return }
                for shot in some { if let stars = found[shot.id] { cull.adopt(stars, of: shot) } }
                starsToFind = waiting.count - start - some.count
            }
        }
    }

    private func stopFindingStars() {
        findingStars?.cancel()
        hasStarsLeft = starsToFind > 0
        starsToFind = 0
    }

    /// Leaves out the photos that could not be read.
    nonisolated private static func stars(of shots: [CardShot], from source: any PhotoSource) async -> [UInt32: Int] {
        await withTaskGroup(of: (UInt32, Int?).self) { group in
            var rest = shots.makeIterator()
            func add() {
                guard !Task.isCancelled, let shot = rest.next() else { return }
                group.addTask(priority: .utility) { (shot.id, try? await source.stars(of: shot.files[0])) }
            }
            for _ in 0..<max(1, source.width) { add() }
            var found: [UInt32: Int] = [:]
            while let (id, stars) = await group.next() {
                found[id] = stars
                add()
            }
            return found
        }
    }

    /// Looking through a card in a reader would otherwise hold up the screen.
    nonisolated private static func contents(of source: any PhotoSource) async throws -> CardContents { try await source.contents() }

    /// Pairs the files and groups them again.
    private func list() {
        shots = CardShot.shots(from: includesMovies ? files : files.filter { !$0.isMovie })
        hidden = includesMovies ? [] : CardShot.shots(from: files.filter(\.isMovie))
        if files.isEmpty { movies = 0 }
        findCopied()
        regroup()
    }

    /// RAW files that were left on the camera's card while shooting, with their sizes, until they are imported.
    /// Two cameras can have files of the same name, so this is a list.
    @Published private(set) var leftOnCard: [LeftRaw] = []
    struct LeftRaw: Equatable { let name: String, size: Int }
    func staysOnCard(_ raw: CameraObject) { leftOnCard.append(LeftRaw(name: raw.fileName, size: raw.size)) }
    private func isOnMacNow(_ name: String, _ size: Int) {
        onHere(name, size)
        if let index = leftOnCard.firstIndex(of: LeftRaw(name: name, size: size)) { leftOnCard.remove(at: index) }
    }

    /// Those among them that are not in the list of the card, where they would be counted as well.
    var unlistedRaws: Int {
        var left = leftOnCard
        guard !left.isEmpty else { return 0 }
        for file in files { if let index = left.firstIndex(of: LeftRaw(name: file.name, size: file.size)) { left.remove(at: index) } }
        return left.count
    }

    /// How many photos of a shoot have a JPEG on the Mac and their RAW only on the card.
    func rawsOnCard(of shoot: CardShoot) -> Int {
        shoot.shots.count { shot in !wasCopied(shot) && shot.files.contains { copied.contains($0.id) && !gone.contains($0.id) } }
    }

    /// Notes a photo that was copied while shooting, so that it is not offered again.
    func remember(_ object: CameraObject, copy: URL) {
        // At worst the photo is offered once more, so this is no reason to alarm anyone.
        try? log.add(name: object.fileName, size: object.size, taken: nil, copy: copy)
        isOnMacNow(object.fileName, object.size)
        // It may be in the list already, if it was taken while the cable was out.
        if phase == .ready, files.contains(where: { $0.name == object.fileName && $0.size == object.size }) {
            findCopied()
            regroup()
        }
    }

    func thumbnail(of shot: CardShot) async -> CGImage? {
        if let ready = thumbnails[shot.id] { return ready }
        guard let source else { return nil }
        let picture = await Self.thumbnail(of: shot.files[0], from: source.photos)
        if let picture, self.source?.id == source.id { thumbnails[shot.id] = picture }
        return picture
    }

    func shot(after shot: CardShot, by step: Int, in shoot: CardShoot) -> CardShot? {
        guard let index = shoot.shots.firstIndex(where: { $0.id == shot.id }), shoot.shots.indices.contains(index + step) else { return nil }
        return shoot.shots[index + step]
    }

    nonisolated static func thumbnail(of file: CardFile, from source: any PhotoSource) async -> CGImage? {
        if source.isFast {
            if file.isMovie { return await frame(of: file) }
            if let small = try? await source.smallPicture(inJPEG: file), let image = picture(small.jpeg, orientation: small.orientation) { return image }
            return await preview(of: file, from: source, maxPixels: 300)
        }
        guard let data = try? await source.thumbnail(of: file), !Task.isCancelled else { return nil }
        let start = file.isMovie ? nil : try? await source.orientation(of: file)
        return picture(data, orientation: start ?? 1)
    }

    nonisolated private static func preview(of file: CardFile, from source: any PhotoSource, maxPixels: Int) async -> CGImage? {
        guard let (jpeg, orientation) = try? await source.preview(of: file), !Task.isCancelled else { return nil }
        return picture(jpeg, orientation: orientation, maxPixels: maxPixels)
    }

    /// - Parameter orientation: nil if the JPEG says it itself.
    nonisolated static func picture(_ jpeg: Data, orientation: UInt32?, maxPixels: Int) -> CGImage? {
        guard let image = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let picture = CGImageSourceCreateThumbnailAtIndex(image, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: orientation == nil,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary) else { return nil }
        return upright(picture, orientation ?? 1)
    }

    nonisolated private static func frame(of file: CardFile) async -> CGImage? {
        guard let url = file.url else { return nil }
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 300, height: 300)
        return try? await maker.image(at: .zero).image
    }

    // MARK: Grouping

    private func regroup() {
        let pause = Self.pauses[pauseIndex]
        shoots = CardShoot.shoots(from: shots, pause: pause, joined: choices.joined, split: choices.split)
        parts = Dictionary(grouping: CardShoot.shoots(from: shots, pause: pause, split: choices.split), by: \.day).mapValues { $0.map(\.id) }
        suggestedNames = CardShoot.suggestedNames(for: shoots)
        let lastDay = shoots.last?.day ?? "", before = advice
        advice = Dictionary(uniqueKeysWithValues: shoots.map {
            ($0.id, Advice.on($0, copied: copied, newest: log.newest(for: $0), lastDay: lastDay))
        })
        // A shoot that was selected for its new photos must not be copied a second time once those are on the Mac.
        for shoot in shoots where advice[shoot.id] == .copied && choices.chosen[shoot.id] == true {
            if let old = before[shoot.id], old != .copied { choices.chosen[shoot.id] = nil }
        }
        findExisting()
    }

    /// Where files belong whose other half, the JPEG of a RAW or the other way round, is already in a shoot.
    private var homes: [UInt32: Shoot] = [:]

    private func findCopied() {
        defer { findHomes() }
        (copied, gone) = ([], [])
        for file in (shots + hidden).flatMap(\.files) {
            let status = log.status(of: file)
            if status != .new || elsewhere[Self.key(file)] != nil { copied.insert(file.id) }
            if status == .copiedAndGone { gone.insert(file.id) }
        }
    }

    /// Photos of the card that came to the Mac another way, as with Finder or EOS Utility, and where they are.
    private var elsewhere: [String: URL] = [:]
    nonisolated private static func key(_ file: CardFile) -> String { "\(file.name)|\(file.size)" }

    /// The photo folder, and those that were added to the library.
    private var placesToLook: [URL] {
        let added = (Storage.defaults.stringArray(forKey: "libraryFolders") ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) }
        return Array(Set([options.root, book.root] + added))
    }

    nonisolated private static func find(_ photos: [CardFile], in folders: [URL]) async -> [String: URL] { search(photos, in: folders) }

    /// A file is the same photo if its kind, its exact size and the second it was taken agree. Its name may have changed.
    /// A slow drive is not waited for longer than a few seconds.
    nonisolated private static func search(_ photos: [CardFile], in folders: [URL]) -> [String: URL] {
        guard !photos.isEmpty else { return [:] }
        let bySize = Dictionary(grouping: photos, by: \.size)
        let end = ContinuousClock.now + .seconds(4)
        var found: [String: URL] = [:]
        for folder in folders {
            let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)
            while let file = all?.nextObject() as? URL {
                if Task.isCancelled || ContinuousClock.now > end { return found }
                guard PhotoKinds.isPhoto(file), let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, let same = bySize[size] else { continue }
                let kind = file.pathExtension.lowercased()
                let photos = same.filter { ($0.name as NSString).pathExtension.lowercased() == kind }
                // Without its time, a photo counts as new: a second copy does less harm than a missing one.
                guard !photos.isEmpty, let taken = PhotoFile(file)?.facts.taken else { continue }
                for photo in photos where abs(photo.taken.timeIntervalSince(taken)) <= 3 { found[key(photo)] = file }
            }
        }
        return found
    }

    private func findHomes() {
        homes = [:]
        for shot in shots where shot.files.count > 1 {
            let missing = shot.files.filter { !copied.contains($0.id) || gone.contains($0.id) }
            guard !missing.isEmpty, missing.count < shot.files.count,
                  let copy = shot.files.lazy.compactMap({ self.log.copy(of: $0) }).first, let shoot = shoot(of: copy) else { continue }
            for file in missing { homes[file.id] = shoot }
        }
    }

    /// The shoot whose folder a photo is in, with its set. Nil if the folder was not made by the app.
    private func shoot(of photo: URL) -> Shoot? {
        let place = ShootFiles.setFolder(of: photo).standardizedFileURL
        var folder = place, inside: [String] = []
        while ShootFolder(folder: folder).day == nil {
            guard folder.pathComponents.count > 2 else { return nil }
            inside.insert(folder.lastPathComponent, at: 0)
            folder.deleteLastPathComponent()
        }
        let known = book.recent.first { $0.folder.standardizedFileURL.path == folder.path }
        let named = ShootFolder(folder: folder)
        var shoot = known.map(book.credited) ?? Shoot(name: named.name, day: named.day ?? "", root: folder.deletingLastPathComponent(),
                                   separatesRaw: place != photo.deletingLastPathComponent().standardizedFileURL, sendsToLightroom: options.sendsToLightroom)
        if known == nil {
            // A caption that was typed for this import belongs to its own shoots.
            shoot.notes = options.notes?.credit
            shoot.preset = options.sendsToLightroom ? options.preset : nil
            guard shoot.folder.standardizedFileURL.path == folder.path else { return nil }
        }
        let set = inside.first ?? ""
        if shoot.setTitle != set { shoot.set = set }
        return shoot
    }

    /// The shoot a file is copied into: the one of its other half, or the one that is named here.
    private func shoot(for file: CardFile, among target: Shoot) -> Shoot {
        guard let home = homes[file.id], home.setFolder.standardizedFileURL != target.setFolder.standardizedFileURL else { return target }
        return home
    }

    /// The folders the chosen photos go to, with the number of photos.
    var destinations: [(folder: URL, title: String, count: Int)] {
        var found: [(folder: URL, title: String, count: Int)] = []
        for shoot in chosenShoots {
            let target = target(of: shoot), ids = Set(files(of: shoot).map(\.id))
            for shot in shoot.shots {
                guard let file = shot.files.first(where: { ids.contains($0.id) }) else { continue }
                let place = self.shoot(for: file, among: target)
                if let index = found.firstIndex(where: { $0.folder == place.folder }) { found[index].count += 1 } else {
                    found.append((place.folder, place.folderTitle, 1))
                }
            }
        }
        return found
    }

    private func findExisting() {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: options.root.path)) ?? []
        existing = [:]
        for day in parts.keys {
            let start = Shoot.folderDate(day) + " "
            existing[day] = folders.filter { $0.hasPrefix(start) }.map { String($0.dropFirst(start.count)) }.sorted()
        }
    }

    func setPause(_ index: Int) {
        let index = min(max(index, 0), Self.pauses.count - 1)
        guard index != pauseIndex, phase != .copying else { return }
        pauseIndex = index
        Storage.defaults.set(index, forKey: Self.pauseKey)
        choices.joined = []
        regroup()
    }

    /// The number of shoots a day falls into by itself.
    func partCount(of day: String) -> Int { parts[day]?.count ?? 1 }

    func isWhole(_ day: String) -> Bool { shoots.filter { $0.day == day }.count == 1 }

    /// Makes one shoot of a day, or goes back to separate ones.
    func setWhole(_ day: String, _ isWhole: Bool) {
        guard phase != .copying, let later = parts[day]?.dropFirst() else { return }
        // A shoot that was split by hand is joined by forgetting the split.
        change {
            if isWhole { $0.joined.formUnion(later); $0.split.subtract(later) } else { $0.joined.subtract(later) }
        }
    }

    func join(_ shoot: CardShoot) {
        guard phase != .copying else { return }
        change { $0.split.remove(shoot.id); $0.joined.insert(shoot.id) }
    }

    func startShoot(at shot: CardShot) {
        guard phase != .copying else { return }
        change { $0.joined.remove(shot.id); $0.split.insert(shot.id) }
    }

    // MARK: Choosing

    func isChosen(_ shoot: CardShoot) -> Bool { choices.chosen[shoot.id] ?? advice[shoot.id]?.isSuggested ?? false }

    func toggle(_ shoot: CardShoot) {
        guard phase != .copying else { return }
        let isChosen = isChosen(shoot)
        change { $0.chosen[shoot.id] = !isChosen }
    }

    /// Whether a photo is one of those that the import would copy, or has copied before.
    func isIncluded(_ shot: CardShot, in shoot: CardShoot) -> Bool { isChosen(shoot) && !choices.excluded.contains(shot.id) }

    /// Leaves photos out, or takes them in if none of them would be copied.
    func toggle(_ shots: [CardShot]) {
        let ids = Set(shots.map(\.id))
        leave(out: shoots.contains { shoot in isChosen(shoot) && shoot.shots.contains { ids.contains($0.id) && !choices.excluded.contains($0.id) } }, shots)
    }

    /// Taking in a photo of a shoot that is not chosen chooses the shoot, but none of its other photos.
    func leave(out isOut: Bool, _ shots: [CardShot]) {
        guard phase != .copying else { return }
        let ids = Set(shots.map(\.id))
        change {
            if isOut { return $0.excluded.formUnion(ids) }
            for shoot in shoots where !isChosen(shoot) {
                // A photo that is on the Mac is copied again only if all of its shoot is.
                let isAgain = advice[shoot.id] == .copied
                guard shoot.shots.contains(where: { ids.contains($0.id) && (isAgain || !wasCopied($0)) }) else { continue }
                $0.chosen[shoot.id] = true
                $0.excluded.formUnion(shoot.shots.map(\.id))
            }
            $0.excluded.subtract(ids)
        }
    }

    func toggle(_ shot: CardShot) { toggle([shot]) }

    /// Leaves out every photo without a flag, so that only the picks are imported.
    func keepOnlyPicks() { keepOnly { $0.flag == .pick } }
    func keepOnlyRated() { keepOnly { $0.stars > 0 } }

    private func keepOnly(_ isWanted: (PhotoMarks) -> Bool) {
        guard phase != .copying else { return }
        let picks = Set(shots.filter { isWanted(cull.marks(of: $0)) }.map(\.id))
        guard !picks.isEmpty else { return }
        change {
            for shoot in shoots {
                let own = shoot.shots.map(\.id)
                $0.excluded.formUnion(own.filter { !picks.contains($0) })
                $0.excluded.subtract(own.filter(picks.contains))
                // Someone who picks a photo wants it, also from a shoot that was not suggested.
                if shoot.shots.contains(where: { picks.contains($0.id) && !wasCopied($0) }) { $0.chosen[shoot.id] = true }
            }
        }
    }

    /// Photos of the chosen shoots that were left out by hand and have never been copied. Nobody
    /// should erase a card in the belief that they are on the Mac.
    var leftOut: [CardShot] {
        shoots.filter(isChosen).flatMap(\.shots).filter { choices.excluded.contains($0.id) && !wasCopied($0) }
    }

    /// What is not on the Mac, movies included, apart from what the last import says was left out by hand. After an
    /// import it is easily forgotten.
    var remaining: [CardShot] {
        let told = Set(summary?.leftOut.map(\.id) ?? []).intersection(choices.excluded)
        return (shots + hidden).filter { !wasCopied($0) && !told.contains($0.id) }
    }

    /// The part of it that the next import would leave behind, although nobody rejected it.
    var forgotten: [CardShot] {
        let coming = Set(shoots.filter(isChosen).flatMap(\.shots).map(\.id))
        return remaining.filter { !coming.contains($0.id) && cull.marks(of: $0).flag != .reject }
    }

    func chooseForgotten() {
        guard phase != .copying else { return }
        let ids = Set(forgotten.map(\.id))
        if !includesMovies, forgotten.contains(where: \.isMovie) { includesMovies = true }
        change {
            for shoot in shoots where shoot.shots.contains(where: { ids.contains($0.id) }) { $0.chosen[shoot.id] = true }
            // Photos stay left out in a shoot that was then not chosen after all.
            $0.excluded.subtract(ids)
        }
    }

    /// The window's own, so that Undo in the Edit menu works.
    weak var undo: UndoManager?

    private func change(_ edit: (inout Choices) -> Void) {
        var new = choices
        edit(&new)
        set(new)
    }

    private func set(_ new: Choices) {
        let old = choices
        guard new != old, phase != .copying else { return }
        choices = new
        undo?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                // Typing is taken back in the text field itself, so a name stays as it is now.
                var old = old
                old.names = model.choices.names
                model.set(old)
            }
        }
        undo?.setActionName(loc("Change of Selection"))
        // Leaving photos out does not move them to another shoot, and must be quick on a full card.
        if new.joined != old.joined || new.split != old.split { regroup() }
    }

    func isKnown(_ file: CardFile) -> Bool { log.status(of: file) != .new || elsewhere[Self.key(file)] != nil }

    func wasCopied(_ shot: CardShot) -> Bool { shot.files.allSatisfy { copied.contains($0.id) } }
    /// Also true for a photo that arrived a moment ago, while the others are still on their way.
    func isOnMac(_ shot: CardShot) -> Bool { shot.files.allSatisfy { copied.contains($0.id) && !gone.contains($0.id) || safe.contains($0.id) } }
    func isGone(_ shot: CardShot) -> Bool { shot.files.contains { gone.contains($0.id) && !safe.contains($0.id) } }
    /// Whether a photo can be ticked. In a shoot with new photos, the ones that were copied before stay out.
    func canChoose(_ shot: CardShot, in shoot: CardShoot) -> Bool { !isOnMac(shot) && (!wasCopied(shot) || advice[shoot.id] == .copied) }

    func suggestedName(of shoot: CardShoot) -> String { suggestedNames[shoot.id] ?? loc("Photos") }

    func existingNames(on day: String) -> [String] { existing[day] ?? [] }

    /// The files an import would copy. Files that were copied before are left out, except when
    /// the whole shoot was copied before and is chosen again on purpose. If some copies are gone, only those are made again.
    private func files(of shoot: CardShoot) -> [CardFile] {
        guard isChosen(shoot) else { return [] }
        let again = advice[shoot.id] == .copied
        let hasGone = again && shoot.shots.contains(where: isGone)
        return shoot.shots.filter { !choices.excluded.contains($0.id) }.flatMap(\.files)
            .filter { hasGone ? gone.contains($0.id) : again || !copied.contains($0.id) }
    }

    func count(in shoot: CardShoot) -> Int {
        let ids = Set(files(of: shoot).map(\.id))
        return shoot.shots.filter { $0.files.contains { ids.contains($0.id) } }.count
    }

    var chosenShoots: [CardShoot] { shoots.filter { count(in: $0) > 0 } }
    var chosenCount: Int { shoots.reduce(0) { $0 + count(in: $1) } }
    var chosenMovies: Int { chosenShoots.reduce(0) { sum, shoot in
        let ids = Set(files(of: shoot).map(\.id))
        return sum + shoot.shots.filter { $0.isMovie && ids.contains($0.id) }.count
    } }
    var chosenBytes: Int { shoots.flatMap(files).reduce(0) { $0 + $1.size } }
    /// Photos the app suggests to copy, whatever was chosen since.
    var suggestedCount: Int {
        shoots.filter { advice[$0.id]?.isSuggested == true }
            .reduce(0) { $0 + $1.shots.filter { !wasCopied($0) && !choices.excluded.contains($0.id) }.count }
    }

    /// Everything on the card, and the part of it that is only there. Movies count also while they are turned off.
    var allCount: Int { shots.count + hidden.count }
    var goneCount: Int { (shots + hidden).reduce(0) { $0 + (isGone($1) ? 1 : 0) } }
    var uncopiedCount: Int { (shots + hidden).reduce(0) { $0 + (wasCopied($1) ? 0 : 1) } }

    /// The shoot, with its folder, that photos of a group go to.
    func target(of shoot: CardShoot) -> Shoot {
        let typed = (choices.names[shoot.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var target = Shoot(name: typed.isEmpty ? suggestedName(of: shoot) : typed, day: shoot.day, root: options.root,
                           separatesRaw: options.separatesRaw, sendsToLightroom: options.sendsToLightroom)
        target.notes = options.notes
        target.preset = options.sendsToLightroom ? options.preset : nil
        // The name of a folder that is there already is taken as it is.
        if !existingNames(on: shoot.day).contains(target.title) { target.nameFolder(by: book.naming, began: shoot.start, camera: cardCamera) }
        return target
    }

    var canStart: Bool { phase == .ready && chosenCount > 0 && !isDiskTooFull }

    /// True when the disk would be left with less than 1 GB.
    var isDiskTooFull: Bool { !hasRoom(on: options.root) }
    var isSecondDiskTooFull: Bool { secondRoot.map { isThere($0) && !hasRoom(on: $0) } ?? false }
    /// The second drive is not connected.
    var isSecondDriveMissing: Bool { secondRoot.map { !isThere($0) } ?? false }

    private func isThere(_ folder: URL) -> Bool { FileManager.default.fileExists(atPath: folder.path) }

    /// Asking the Mac takes about as long as drawing a frame, and the screen wants to know on every change.
    private var room: [URL: (free: Int64, asked: Date)] = [:]

    private func hasRoom(on root: URL) -> Bool { free(on: root).map { $0 >= Int64(chosenBytes) + 1_000_000_000 } ?? true }

    private func free(on root: URL) -> Int64? {
        if let known = room[root], -known.asked.timeIntervalSinceNow < 2 { return known.free }
        var folder = root
        while !isThere(folder), folder.path != "/" { folder.deleteLastPathComponent() }
        guard let free = DriveSpace.free(at: folder) else { return nil }
        room[root] = (free, Date())
        return free
    }

    func chooseRoot() {
        guard let folder = Self.pickFolder(from: options.root, message: loc("Choose where shoots are kept.")) else { return }
        options.root = folder
        findExisting()
    }

    func chooseSecondRoot() {
        guard let folder = Self.pickFolder(from: secondRoot, message: loc("Choose a folder on another drive for a second copy.")) else { return }
        secondRoot = folder
    }

    func stopSecondCopies() { secondRoot = nil }

    /// A copy on the same drive is lost together with the first.
    var isSecondOnSameDrive: Bool {
        func volume(_ folder: URL) -> NSObject? {
            var folder = folder
            while !isThere(folder), folder.path != "/" { folder.deleteLastPathComponent() }
            return (try? folder.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        }
        guard let secondRoot, isThere(secondRoot), let one = volume(options.root), let other = volume(secondRoot) else { return false }
        return one == other
    }

    static func pickFolder(from start: URL?, message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = start
        panel.message = message
        panel.prompt = loc("Choose")
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }
        FolderAccess.shared.keep([folder])
        return folder
    }

    // MARK: Copying

    private struct Job {
        let file: CardFile
        let shoot: Shoot
    }

    private struct Outcome: Sendable {
        let index: Int
        var url: URL?
        var hasSecondCopy = false
        var error: (any Error)?
        var secondError: (any Error)?
        var notesError: (any Error)?
        /// Given on the camera.
        var stars: Int?
    }

    // MARK: Photos that are on the Mac already

    /// Whether the question is open.
    @Published var asksAboutDuplicates = false
    /// What it is about. It stays the same while the question closes.
    private(set) var question = Question()
    struct Question {
        var twice: [CardShot] = []
        var folders: [String] = []
        var new = 0
    }

    /// The photos an import would copy although they are on the Mac.
    func duplicates(in shoot: CardShoot) -> [CardShot] {
        guard advice[shoot.id] == .copied else { return [] }
        let ids = Set(files(of: shoot).map(\.id)).intersection(copied).subtracting(gone)
        return ids.isEmpty ? [] : shoot.shots.filter { $0.files.contains { ids.contains($0.id) } }
    }
    var duplicates: [CardShot] { shoots.flatMap(duplicates) }

    /// The names of the folders they are in.
    var duplicateFolders: [String] {
        var names: [String] = []
        for file in duplicates.compactMap(\.files.first) {
            guard let copy = log.copy(of: file) ?? elsewhere[Self.key(file)] else { continue }
            let name = shoot(of: copy)?.folderTitle ?? ShootFiles.setFolder(of: copy).lastPathComponent
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// Starts the import, but asks first if photos would be on the Mac twice.
    func startOrAsk() {
        let twice = duplicates
        guard canStart, !twice.isEmpty else { return start() }
        question = Question(twice: twice, folders: duplicateFolders, new: chosenCount - twice.count)
        asksAboutDuplicates = true
    }

    /// Imports what is new, and leaves alone what is on the Mac.
    func startWithoutDuplicates() {
        for shoot in shoots where !duplicates(in: shoot).isEmpty { choices.chosen[shoot.id] = nil }
        start()
    }

    func start() {
        // An import counts on the room there is now.
        room = [:]
        guard let source, canStart else {
            // The drive can have filled up since the button was drawn. The side panel says so.
            if isDiskTooFull { showsInspector = true }
            return objectWillChange.send()
        }
        safe = []
        book.rereadNames()
        // The copies tell their stars themselves.
        stopFindingStars()
        let jobs = shoots.flatMap { shoot in
            let target = target(of: shoot)
            return files(of: shoot).map { Job(file: $0, shoot: self.shoot(for: $0, among: target)) }
        }
        reading?.cancel()
        phase = .copying
        progress = Progress(allFiles: jobs.count, allBytes: jobs.reduce(0) { $0 + $1.file.size })
        summary = Summary()
        showsInspector = true
        // Taken back afterwards, a choice would tick photos again that are copied by then.
        undo?.removeAllActions(withTarget: self)
        copying = Task { await copy(jobs, from: source) }
    }

    /// The file on its way is given up. It stays on the card, and no half file is left behind.
    func stop() { copying?.cancel() }

    func finish() async {
        copying?.cancel()
        await copying?.value
    }

    private func copy(_ jobs: [Job], from source: ImportSource) async {
        let partners = Dictionary(shots.flatMap { shot in shot.files.map { ($0.id, shot) } }, uniquingKeysWith: { first, _ in first })
        // A second copy gets a name of its own. One that replaces a lost copy goes back to its partner.
        let again = Set(jobs.map(\.file.id)).intersection(copied).subtracting(gone)
        let second = secondRoot.flatMap { isThere($0) && hasRoom(on: $0) ? $0 : nil }
        var result = Summary()
        result.isOnTwoDrives = !isSecondOnSameDrive
        result.leftOut = leftOut
        if secondRoot != nil, second == nil {
            result.problems.append(isSecondDriveMissing ? loc("The folder for second copies was not found, so there is only one copy.")
                : loc("The drive for second copies is full, so there is only one copy."))
        }
        var stems: Set<UInt32> = []
        var touched: [URL: Shoot] = [:]
        var swept: Set<URL> = []
        /// Photos that were chosen and are still only on the card.
        var undone = Set(jobs.map(\.file.id))
        var next = 0, isEnding = false, isCutOff = false
        let began = ContinuousClock.now
        // Awake until the last photo is safe, also with the screen locked.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: loc("Importing photos"))
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let turns = Turns(source.photos.width)
        let book = book
        let count: @Sendable (Int) -> Void = { [weak self] bytes in Task { @MainActor in self?.arrived(bytes, since: began) } }

        await withTaskGroup(of: Outcome.self) { group in
            @MainActor func add() {
                guard next < jobs.count, !isEnding, !Task.isCancelled else { return }
                let (index, job) = (next, jobs[next])
                next += 1
                let old = promised[source.id]?[job.file.id].flatMap { $0.shoot == job.shoot ? $0 : nil }
                let place = old ?? destination(of: job.file, in: partners[job.file.id], for: job.shoot, isAgain: again.contains(job.file.id))
                promised[source.id, default: [:]][job.file.id] = place
                if swept.insert(place.folder).inserted { PhotoStore.clearLeftovers(in: place.folder) }
                group.addTask {
                    await Self.copy(job.file, number: index, from: source.photos, to: place, second: second, shoot: job.shoot, turns: turns, count: count) { copy in
                        await book.fileName(for: place, at: copy, taken: job.file.taken, camera: source.kind == .camera ? source.name : nil)
                    }
                }
            }
            // One more than can be read at once: while a photo is written out and checked, the next is on its way.
            for _ in 0...source.photos.width { add() }
            while let outcome = await group.next() {
                let job = jobs[outcome.index]
                if let url = outcome.url {
                    undone.remove(job.file.id)
                    safe.insert(job.file.id)
                    promised[source.id]?[job.file.id] = nil
                    if stems.insert(partners[job.file.id]?.id ?? job.file.id).inserted {
                        if job.file.isMovie { result.movies += 1 } else { result.photos += 1 }
                    }
                    result.bytes += job.file.size
                    if outcome.hasSecondCopy { result.secondCopies += 1 }
                    if let error = outcome.secondError {
                        result.problems.append(loc("\(url.lastPathComponent) is copied, but has no second copy. \(error.localizedDescription)"))
                    }
                    if let error = outcome.notesError {
                        result.problems.append(loc("\(url.lastPathComponent) is copied, but its copyright and caption are not saved. \(error.localizedDescription)"))
                    }
                    touched[job.shoot.folder] = job.shoot
                    if !result.folders.contains(job.shoot.folder) { result.folders.append(job.shoot.folder) }
                    if let stars = outcome.stars, let shot = partners[job.file.id] { cull.adopt(stars, of: shot) }
                    note(url, of: job, shot: partners[job.file.id], stars: outcome.stars ?? 0, in: &result)
                } else if let error = outcome.error {
                    result.left += 1
                    // Given up on purpose, or together with the camera.
                    let isGone = self.source == nil || CameraError.isLinkLost(error)
                    if isGone { (isEnding, isCutOff) = (true, true) } else if !(error is CancellationError) {
                        result.problems.append(loc("\(job.file.name) was not copied. The original is untouched. \(error.localizedDescription)"))
                        // A full disk will not take the next photo either.
                        if (error as? CocoaError)?.code == .fileWriteOutOfSpace { isEnding = true }
                    }
                }
                progress.files += 1
                updateDock()
                add()
            }
        }
        result.left += jobs.count - next
        result.seconds = (ContinuousClock.now - began) / .seconds(1)
        let isGone = self.source == nil
        if isGone || isCutOff, result.left > 0 {
            result.problems.insert(loc("\(source.name) was disconnected. The import goes on by itself when it is back."), at: 0)
            interrupted = source.id
        }
        summary = result
        needsLook = !isOpen && (result.left > 0 || !result.problems.isEmpty)
        // After an import that was stopped, the same choice can simply go on.
        if result.left == 0 { choices.chosen = [:] }
        phase = isGone ? .noSource : .ready
        choices.excluded = choices.excluded.union(late.rejected).subtracting(late.wanted)
        late = ([], [])
        safe = []
        findCopied()
        regroup()
        // Without this they would look as if they had been left out on purpose.
        for shoot in shoots where shoot.shots.contains(where: { $0.files.contains { undone.contains($0.id) } }) { choices.chosen[shoot.id] = true }
        touched.values.forEach(onCopied)
        updateDock()
        if !NSApplication.shared.isActive { NSApplication.shared.requestUserAttention(.informationalRequest) }
        if isGone {
            kept[source.id] = (choices, shots)
            (files, shots, hidden) = ([], [], [])
            choose(sources.last?.id)
        } else if ejects, source.kind == .card, lockedCount == 0, result.left == 0, result.problems.isEmpty {
            eject()
        } else if hasStarsLeft {
            findStars()
        }
    }

    /// What happens to a copy that is safe: it is remembered, and passed on.
    /// - Parameter stars: what the file itself says.
    private func note(_ url: URL, of job: Job, shot: CardShot?, stars: Int, in result: inout Summary) {
        do {
            try log.add(name: job.file.name, size: job.file.size, taken: job.file.taken, copy: url)
        } catch {
            result.problems.append(loc("\(url.lastPathComponent) is copied, but will be offered again. \(error.localizedDescription)"))
        }
        isOnMacNow(job.file.name, job.file.size)
        if !job.file.isMovie { onSaved(url, job.shoot) }
        defer { if let shot, !job.file.isMovie { mark(url, as: shot, hasStars: stars > 0, isInLightroom: job.shoot.sendsToLightroom) } }
        // Lightroom does not read the other kinds of movies.
        guard job.shoot.sendsToLightroom, !job.file.isMovie || ["MP4", "MOV"].contains(url.pathExtension.uppercased()) else { return }
        do { try lightroom.send(url, to: job.shoot) } catch {
            result.problems.append(loc("\(url.lastPathComponent) is copied, but was not sent to Lightroom. \(error.localizedDescription)"))
        }
    }

    private func mark(_ copy: URL, as shot: CardShot, hasStars: Bool, isInLightroom: Bool) {
        let photo = cull.address(of: shot), marks = cull.marks[photo], before = copies[photo]?.marks
        copies[photo, default: (marks, [])].files.append((copy, isInLightroom))
        // Lightroom reads the stars in the file. Those that were taken away here must not come back there.
        if !marks.isEmpty || hasStars { pass(marks, before: before, to: copy, isInLightroom: isInLightroom) }
    }

    private func pass(_ marks: PhotoMarks, before: PhotoMarks?, to copy: URL, isInLightroom: Bool) {
        onMarked(marks, before, copy)
        if isInLightroom { lightroom.mark([copy: marks]) }
    }

    nonisolated private static func copy(_ file: CardFile, number: Int, from source: any PhotoSource, to place: Place, second: URL?, shoot: Shoot,
                                         turns: Turns, count: @escaping @Sendable (Int) -> Void, namer: @escaping PhotoNamer) async -> Outcome {
        var outcome = Outcome(index: number)
        do {
            if file.isMovie, !source.isFast {
                await turns.take()
                let isWhole = try? await source.isWhole(movie: file)
                await turns.give()
                guard isWhole == true else { throw ImportProblem.movieTooLarge }
            }
            let url = try await PhotoStore.save(file, from: Queued(source: source, turns: turns), in: place.folder, progress: count, namer: namer)
            // Finder then shows when a photo was taken, not when it was copied. Not worth failing for.
            let taken = CameraClock.local(file.taken)
            try? FileManager.default.setAttributes([.creationDate: taken, .modificationDate: taken], ofItemAtPath: url.path)
            outcome.url = url
            // Read from the copy, which takes no time, also when the camera is on a cable.
            if !file.isMovie { outcome.stars = try? await CardFolder(root: place.folder).stars(of: CardFile(object: file.object, taken: file.taken, url: url)) }
            var sidecar: URL?
            do { sidecar = try shoot.notes?.write(beside: url, in: shoot) } catch { outcome.notesError = error }
            if let second {
                do {
                    let folder = second.appendingPathComponent(String(place.folder.path.dropFirst(shoot.root.path.count)), isDirectory: true)
                    for file in [url, sidecar].compactMap({ $0 }) { _ = try await PhotoStore.duplicate(file, in: folder) }
                    outcome.hasSecondCopy = true
                } catch { outcome.secondError = error }
            }
        } catch { outcome.error = error }
        return outcome
    }

    private func arrived(_ bytes: Int, since began: ContinuousClock.Instant) {
        guard phase == .copying else { return }
        progress.bytes += bytes
        progress.speed = Double(progress.bytes) / max(0.001, (ContinuousClock.now - began) / .seconds(1))
    }

    /// The Dock shows how far a long import is, while another app or live view is in front.
    private func updateDock() {
        let isCopying = phase == .copying && progress.allBytes > 0
        NSApplication.shared.dockTile.badgeLabel = isCopying ? (Double(progress.bytes) / Double(progress.allBytes)).formatted(.percent.precision(.fractionLength(0))) : nil
    }

    var canEject: Bool { source?.kind == .card && phase != .copying }

    func eject() {
        guard canEject, let card = source?.photos as? CardFolder else { return }
        problem = nil
        reading?.cancel()
        Task {
            do { try await FileManager.default.unmountVolume(at: card.root, options: [.allPartitionsAndEjectDisk, .withoutUI]) } catch {
                problem = loc("The card could not be ejected. \(error.localizedDescription)")
            }
        }
    }

    /// Whose card this is, as its newest photo says.
    nonisolated private static func camera(of photo: CardFile?) async -> String? {
        guard let file = photo?.url else { return nil }
        return await ShootBook.details(of: file).camera
    }

    private func destination(of file: CardFile, in shot: CardShot?, for shoot: Shoot, isAgain: Bool) -> Place {
        let fileExtension = (file.name as NSString).pathExtension
        // An import that ended between a RAW and its JPEG goes on with the same name.
        if !isAgain, let partner = shot?.files.first(where: { $0.id != file.id }).flatMap({ log.copy(of: $0) }) {
            let folder = partner.deletingLastPathComponent()
            let kind = RawHold<CardFile>.isRaw(file.name) ? "RAW" : "JPEG"
            let isApart = ShootFiles.setFolder(of: partner) != folder
            return Place(folder: isApart ? folder.deletingLastPathComponent().appendingPathComponent(kind, isDirectory: true) : folder,
                         fileName: "\(partner.deletingPathExtension().lastPathComponent).\(fileExtension)", shoot: shoot)
        }
        return book.place(importing: file.name, in: shoot, source: source?.id ?? "", photo: "\(shot?.id ?? file.id)")
    }

    func showInFinder() {
        if let folders = summary?.folders, !folders.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(folders) }
    }

    nonisolated private static let painter = CIContext()

    /// Cuts the black bars off the camera's small picture and turns it upright.
    nonisolated private static func picture(_ jpeg: Data, orientation: UInt32) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let whole = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let height = min(whole.height, Int((Double(whole.width) / 1.5).rounded()))
        guard whole.width > whole.height, height > 0,
              let image = whole.cropping(to: CGRect(x: 0, y: (whole.height - height) / 2, width: whole.width, height: height)) else { return whole }
        return upright(image, orientation)
    }

    nonisolated private static func upright(_ image: CGImage, _ orientation: UInt32) -> CGImage? {
        guard [3, 6, 8].contains(orientation) else { return image }
        let turned = CIImage(cgImage: image).oriented(forExifOrientation: Int32(orientation))
        return painter.createCGImage(turned, from: turned.extent)
    }
}

private enum ImportProblem: LocalizedError {
    case movieTooLarge

    var errorDescription: String? { loc("The camera cannot send a movie of over 4 GB whole. Put the card into a reader to import it.") }
}

/// Lets a few readers through at a time, in the order they came.
private actor Turns {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ count: Int) { free = count }

    func take() async {
        if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
    }

    func give() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }
}

/// Reads one file from start to end before the next has its turn.
private struct Queued: PhotoSource {
    let source: any PhotoSource
    let turns: Turns

    var width: Int { source.width }
    var chunkSize: Int { source.chunkSize }
    var isFast: Bool { source.isFast }

    func contents() async throws -> CardContents { try await source.contents() }
    func bytes(of file: CardFile, from offset: Int, count: Int) async throws -> Data { try await source.bytes(of: file, from: offset, count: count) }

    func thumbnail(of file: CardFile) async throws -> Data { try await source.thumbnail(of: file) }
    func orientation(of file: CardFile) async throws -> UInt32 { try await source.orientation(of: file) }

    func read(_ file: CardFile, receive: @Sendable (Data) throws -> Void) async throws {
        await turns.take()
        do {
            try Task.checkCancellation()
            try await source.read(file, receive: receive)
            await turns.give()
        } catch {
            await turns.give()
            throw error
        }
    }
}
