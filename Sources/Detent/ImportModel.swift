import AppKit
import Cameras
import CoreImage
import ImageIO
import Ingest
import Shoots

/// Copies photos that are already on the memory card into shoots. It only ever reads the card.
@MainActor
final class ImportModel: ObservableObject {
    enum Phase: Equatable {
        case noCamera, reading, ready, copying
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
        var folders: [URL] = []
        var problems: [String] = []
        /// Photos that were chosen but not reached, because it was stopped or the camera left.
        var left = 0
    }

    /// How long a break has to be to start a new shoot. The last choice looks at the day only.
    static let pauses: [TimeInterval?] = [900, 1800, 3600, 7200, 3 * 3600, 4 * 3600, 6 * 3600, nil]

    @Published private(set) var phase = Phase.noCamera
    @Published private(set) var progress = Progress()
    @Published private(set) var summary: Summary?
    /// An import ended behind the shooting screen and left photos on the card.
    @Published private(set) var needsLook = false
    @Published private(set) var cameraName = "the camera"
    @Published private(set) var movies = 0
    /// Oldest first.
    @Published private(set) var shoots: [CardShoot] = []
    @Published private(set) var advice: [UInt32: Advice] = [:]
    @Published private(set) var pauseIndex: Int
    /// Typed names, by shoot.
    @Published var names: [UInt32: String] = [:]
    /// Where photos go and how they are named. Its name and day are not used.
    @Published var options: Shoot
    /// Single photos that were clicked away.
    @Published private(set) var excluded: Set<UInt32> = []
    @Published private var chosen: [UInt32: Bool] = [:]
    @Published var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            if isOpen {
                if phase != .copying, !needsLook { summary = nil }
                needsLook = false
                followLastShoot()
                read()
            }
            onOpen(isOpen)
        }
    }

    /// The choices of the last shoot. They are used here until one is changed here, so that an
    /// import that was stopped goes on in the same folder.
    private var offered: Shoot
    private func followLastShoot() {
        let new = book.draft(sendsToLightroom: lightroom.isInstalled)
        if options == offered, phase != .copying { options = new }
        offered = new
    }

    var onOpen: (Bool) -> Void = { _ in }
    var onCopied: (Shoot) -> Void = { _ in }

    let lightroom: LightroomLink
    private let book: ShootBook
    private var session: (any RemoteCamera)?
    /// Called with everything on the card each time it was read.
    var onListed: ([CardFile]) -> Void = { _ in }
    /// New for each launch, so that the demo starts afresh.
    private static let demoLogFile = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
    private var log = CopyLog(file: ImportModel.logFile)
    private var shots: [CardShot] = []
    /// Files that were copied before.
    private var copied: Set<UInt32> = []
    private var joined: Set<UInt32> = []
    private var split: Set<UInt32> = []
    private var suggestedNames: [UInt32: String] = [:]
    /// Shoots that already have a folder on the Mac, by day.
    private var existing: [String: [String]] = [:]
    /// The shoots of each day before any were joined.
    private var parts: [String: [UInt32]] = [:]
    private var thumbnails: [UInt32: CGImage] = [:]
    private var reading: Task<Void, Never>?
    private var copying: Task<Void, Never>?

    private static let pauseKey = "importPause"
    private static let logFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Detent/Copied photos.txt")

    init(shoots: ShootBook, lightroom: LightroomLink) {
        book = shoots
        self.lightroom = lightroom
        offered = shoots.draft(sendsToLightroom: lightroom.isInstalled)
        options = offered
        let saved = UserDefaults.standard.object(forKey: Self.pauseKey) as? Int
        pauseIndex = saved.flatMap { Self.pauses.indices.contains($0) ? $0 : nil } ?? 3
    }

    // MARK: Reading the card

    func connect(_ session: any RemoteCamera, camera: String, isDemo: Bool) {
        self.session = session
        cameraName = camera
        // The demo camera's photos must not count as copied from a real one.
        log = CopyLog(file: isDemo ? Self.demoLogFile : Self.logFile)
        read()
    }

    func isKnown(_ file: CardFile) -> Bool { log.status(of: file) != .new }

    func disconnect() {
        reading?.cancel()
        copying?.cancel()
        session = nil
        // Another card may be in the camera next time, with the same numbers for other photos.
        shots = []
        thumbnails = [:]
        (joined, split, excluded, chosen, names) = ([], [], [], [:], [:])
        movies = 0
        if phase != .copying { phase = .noCamera }
        regroup()
    }

    func read() {
        guard let session, phase != .copying else { return }
        reading?.cancel()
        if shots.isEmpty { phase = .reading }
        reading = Task {
            do {
                let contents = try await session.cardContents()
                guard !Task.isCancelled, phase != .copying else { return }
                movies = contents.movies
                shots = CardShot.shots(from: contents.photos)
                phase = .ready
                onListed(contents.photos)
                findCopied()
                regroup()
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, phase != .copying else { return }
                phase = .failed(error.localizedDescription)
            }
        }
    }

    /// Notes a photo that was copied while shooting, so that it is not offered again.
    func remember(_ object: CameraObject, copy: URL) {
        // At worst the photo is offered once more, so this is no reason to alarm anyone.
        try? log.add(name: object.fileName, size: object.size, taken: nil, copy: copy)
    }

    func thumbnail(of shot: CardShot) async -> CGImage? {
        if let ready = thumbnails[shot.id] { return ready }
        guard let session else { return nil }
        let file = shot.files[0]
        guard let data = try? await session.thumbnail(of: file), !Task.isCancelled else { return nil }
        let orientation = (try? await session.orientation(of: file)) ?? 1
        guard let picture = Self.picture(data, orientation: orientation) else { return nil }
        thumbnails[shot.id] = picture
        return picture
    }

    // MARK: Grouping

    private func regroup() {
        let pause = Self.pauses[pauseIndex]
        shoots = CardShoot.shoots(from: shots, pause: pause, joined: joined, split: split)
        parts = Dictionary(grouping: CardShoot.shoots(from: shots, pause: pause, split: split), by: \.day).mapValues { $0.map(\.id) }
        suggestedNames = CardShoot.suggestedNames(for: shoots)
        let lastDay = shoots.last?.day ?? ""
        advice = Dictionary(uniqueKeysWithValues: shoots.map {
            ($0.id, Advice.on($0, copied: copied, newest: log.newest, lastDay: lastDay))
        })
        findExisting()
    }

    private func findCopied() {
        copied = Set(shots.flatMap(\.files).filter { log.status(of: $0) != .new }.map(\.id))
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
        UserDefaults.standard.set(index, forKey: Self.pauseKey)
        joined = []
        regroup()
    }

    /// The number of shoots a day falls into by itself.
    func partCount(of day: String) -> Int { parts[day]?.count ?? 1 }

    func isWhole(_ day: String) -> Bool { shoots.filter { $0.day == day }.count == 1 }

    /// Makes one shoot of a day, or goes back to separate ones.
    func setWhole(_ day: String, _ isWhole: Bool) {
        guard phase != .copying, let later = parts[day]?.dropFirst() else { return }
        // A shoot that was split by hand is joined by forgetting the split.
        if isWhole { joined.formUnion(later); split.subtract(later) } else { joined.subtract(later) }
        regroup()
    }

    func join(_ shoot: CardShoot) {
        guard phase != .copying else { return }
        split.remove(shoot.id)
        joined.insert(shoot.id)
        regroup()
    }

    func startShoot(at shot: CardShot) {
        guard phase != .copying else { return }
        joined.remove(shot.id)
        split.insert(shot.id)
        regroup()
    }

    // MARK: Choosing

    func isChosen(_ shoot: CardShoot) -> Bool { chosen[shoot.id] ?? advice[shoot.id]?.isSuggested ?? false }

    func toggle(_ shoot: CardShoot) {
        guard phase != .copying else { return }
        chosen[shoot.id] = !isChosen(shoot)
    }

    func toggle(_ shot: CardShot) {
        guard phase != .copying else { return }
        if excluded.remove(shot.id) == nil { excluded.insert(shot.id) }
    }

    func wasCopied(_ shot: CardShot) -> Bool { shot.files.allSatisfy { copied.contains($0.id) } }

    func suggestedName(of shoot: CardShoot) -> String { suggestedNames[shoot.id] ?? "Photos" }

    func existingNames(on day: String) -> [String] { existing[day] ?? [] }

    /// The files an import would copy. Files that were copied before are left out, except when
    /// the whole shoot was copied before and is chosen again on purpose.
    private func files(of shoot: CardShoot) -> [CardFile] {
        guard isChosen(shoot) else { return [] }
        let again = advice[shoot.id] == .copied
        return shoot.shots.filter { !excluded.contains($0.id) }.flatMap(\.files).filter { again || !copied.contains($0.id) }
    }

    func count(in shoot: CardShoot) -> Int {
        let ids = Set(files(of: shoot).map(\.id))
        return shoot.shots.filter { $0.files.contains { ids.contains($0.id) } }.count
    }

    var chosenShoots: [CardShoot] { shoots.filter { count(in: $0) > 0 } }
    var chosenCount: Int { shoots.reduce(0) { $0 + count(in: $1) } }
    var chosenBytes: Int { shoots.flatMap(files).reduce(0) { $0 + $1.size } }
    /// Photos the app suggests to copy, whatever was chosen since.
    var suggestedCount: Int {
        shoots.filter { advice[$0.id]?.isSuggested == true }
            .reduce(0) { $0 + $1.shots.filter { !wasCopied($0) && !excluded.contains($0.id) }.count }
    }

    /// The shoot, with its folder, that photos of a group go to.
    func target(of shoot: CardShoot) -> Shoot {
        let typed = (names[shoot.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return Shoot(name: typed.isEmpty ? suggestedName(of: shoot) : typed, day: shoot.day, root: options.root,
                     nameParts: options.nameParts, separatesRaw: options.separatesRaw, sendsToLightroom: options.sendsToLightroom)
    }

    var canStart: Bool { phase == .ready && chosenCount > 0 && !isDiskTooFull }

    /// True when the disk would be left with less than 1 GB.
    var isDiskTooFull: Bool {
        var folder = options.root
        while !FileManager.default.fileExists(atPath: folder.path), folder.path != "/" { folder.deleteLastPathComponent() }
        guard let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage else { return false }
        return free < Int64(chosenBytes) + 1_000_000_000
    }

    func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = options.root
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let folder = panel.url {
            options.root = folder
            findExisting()
        }
    }

    // MARK: Copying

    func start() {
        guard let session, canStart else { return }
        let jobs = shoots.flatMap { shoot in
            let target = target(of: shoot)
            return files(of: shoot).map { (file: $0, shoot: target) }
        }
        reading?.cancel()
        phase = .copying
        progress = Progress(allFiles: jobs.count, allBytes: jobs.reduce(0) { $0 + $1.file.size })
        summary = Summary()
        copying = Task { await copy(jobs, from: session) }
    }

    /// Ends after the photo that is on its way, so that no half photo is left.
    func stop() { copying?.cancel() }

    func finish() async {
        copying?.cancel()
        await copying?.value
    }

    private func copy(_ jobs: [(file: CardFile, shoot: Shoot)], from session: any RemoteCamera) async {
        let partners = Dictionary(shots.flatMap { shot in shot.files.map { ($0.id, shot) } }, uniquingKeysWith: { first, _ in first })
        let again = Set(jobs.map(\.file.id)).intersection(copied)
        var result = Summary()
        var stems: Set<UInt32> = []
        var touched: [URL: Shoot] = [:]
        /// Photos that were chosen and are still only on the card.
        var undone = Set(jobs.map(\.file.id))
        let began = ContinuousClock.now
        for (index, job) in jobs.enumerated() {
            if Task.isCancelled {
                result.left = jobs.count - index
                break
            }
            let shot = partners[job.file.id]
            do {
                let place = destination(of: job.file, in: shot, for: job.shoot, isAgain: again.contains(job.file.id))
                let url = try await PhotoStore.save(job.file.object, from: session, in: place.folder, as: place.fileName)
                // Finder then shows when a photo was taken, not when it was copied. Not worth failing for.
                let taken = CameraClock.local(job.file.taken)
                try? FileManager.default.setAttributes([.creationDate: taken, .modificationDate: taken], ofItemAtPath: url.path)
                undone.remove(job.file.id)
                if stems.insert(shot?.id ?? job.file.id).inserted { result.photos += 1 }
                touched[job.shoot.folder] = job.shoot
                if !result.folders.contains(job.shoot.folder) { result.folders.append(job.shoot.folder) }
                do {
                    try log.add(name: job.file.name, size: job.file.size, taken: job.file.taken, copy: url)
                } catch {
                    result.problems.append("\(url.lastPathComponent) is copied, but will be offered again. \(error.localizedDescription)")
                }
                if job.shoot.sendsToLightroom {
                    do { try lightroom.send(url, to: job.shoot) } catch {
                        result.problems.append("\(url.lastPathComponent) is copied, but was not sent to Lightroom. \(error.localizedDescription)")
                    }
                }
            } catch is CancellationError {
                // Stopped while waiting for a busy camera. The photo is simply not copied yet.
                result.left = jobs.count - index
                break
            } catch {
                if self.session == nil || [.disconnected, .noReply].contains(error as? CameraError) {
                    result.problems.append("The camera is no longer connected.")
                    result.left = jobs.count - index
                    break
                }
                result.problems.append("\(job.file.name) was not copied and is still on the card. \(error.localizedDescription)")
                // A full disk will not take the next photo either.
                if (error as? CocoaError)?.code == .fileWriteOutOfSpace {
                    result.left = jobs.count - index - 1
                    break
                }
            }
            progress.files += 1
            progress.bytes += job.file.size
            progress.speed = Double(progress.bytes) / ((ContinuousClock.now - began) / .seconds(1))
        }
        summary = result
        needsLook = !isOpen && (result.left > 0 || !result.problems.isEmpty)
        // After an import that was stopped, the same choice can simply go on.
        if result.left == 0 { chosen = [:] }
        phase = self.session == nil ? .noCamera : .ready
        findCopied()
        regroup()
        // Without this they would look as if they had been left out on purpose.
        for shoot in shoots where shoot.shots.contains(where: { $0.files.contains { undone.contains($0.id) } }) { chosen[shoot.id] = true }
        touched.values.forEach(onCopied)
        if self.session != nil, self.session !== session { read() }
    }

    private func destination(of file: CardFile, in shot: CardShot?, for shoot: Shoot, isAgain: Bool) -> Place {
        let fileExtension = (file.name as NSString).pathExtension
        // An import that ended between a RAW and its JPEG goes on with the same number.
        if !isAgain, let partner = shot?.files.first(where: { $0.id != file.id }).flatMap({ log.copy(of: $0) }) {
            let folder = partner.deletingLastPathComponent()
            let kind = ["CR3", "CR2", "CRW"].contains(fileExtension.uppercased()) ? "RAW" : "JPEG"
            let isApart = ShootFiles.setFolder(of: partner) != folder
            return Place(folder: isApart ? folder.deletingLastPathComponent().appendingPathComponent(kind, isDirectory: true) : folder,
                         fileName: "\(partner.deletingPathExtension().lastPathComponent).\(fileExtension)", shoot: shoot)
        }
        // The camera's number for the shot, because file names come back after 9999 photos.
        return book.place(importing: "\(shot?.id ?? file.id).\(fileExtension)", in: shoot, camera: cameraName)
    }

    func showInFinder() {
        if let folders = summary?.folders, !folders.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(folders) }
    }

    private static let painter = CIContext()

    /// Cuts the black bars off the camera's small picture and turns it upright.
    private static func picture(_ jpeg: Data, orientation: UInt32) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let whole = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let height = min(whole.height, Int((Double(whole.width) / 1.5).rounded()))
        guard whole.width > whole.height, height > 0,
              let image = whole.cropping(to: CGRect(x: 0, y: (whole.height - height) / 2, width: whole.width, height: height)) else { return whole }
        guard [3, 6, 8].contains(orientation) else { return image }
        let turned = CIImage(cgImage: image).oriented(forExifOrientation: Int32(orientation))
        return painter.createCGImage(turned, from: turned.extent)
    }
}
