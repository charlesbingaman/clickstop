import AppKit
import Cameras
import CameraSimulator
import ImageIO
import Ingest
import LiveTools
import Shoots
import SwiftUI

/// One press of the shutter: a RAW and its JPEG are the same photo.
struct Photo: Identifiable {
    let name: String
    let folder: URL
    var files: [URL]
    var preview: CGImage?
    var shoot: Shoot?
    var id: URL { folder.appendingPathComponent(name) }
}

/// The live view as it comes in.
@MainActor
final class LivePicture: ObservableObject {
    @Published fileprivate(set) var frame: CGImage?
    fileprivate(set) var histogram = Histogram()
    fileprivate(set) var focus: [FocusFrame] = []
    /// The newest picture as the camera sent it, without assistants.
    fileprivate(set) var jpeg: Data?
    /// Where to measure the color, as fractions of the picture on screen.
    var probe: CGPoint?
    fileprivate(set) var patch: Patch?
    fileprivate(set) var count = 0

    /// The color at the probe once this many new pictures have come in, or nil if they do not.
    func patch(after frames: Int) async -> Patch? {
        let wanted = count + frames
        for _ in 0..<200 {
            if count >= wanted { return patch }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }
}

@MainActor
final class ShootingModel: ObservableObject {
    @Published private(set) var status = "Plug in the camera with a USB cable and turn it on. Detent finds it by itself."
    @Published private(set) var cameraName: String?
    /// The picture changes 28 times a second, so only the views that draw it follow it.
    let live = LivePicture()
    @Published private(set) var hasFrame = false
    private(set) var frame: CGImage? {
        get { live.frame }
        set {
            live.frame = newValue
            if newValue == nil { live.jpeg = nil }
            if hasFrame != (newValue != nil) { hasFrame = newValue != nil }
        }
    }
    /// What the live view showed when the connection was lost.
    @Published private(set) var lastFrame: CGImage?
    /// Photos that were taken without the cable and are being copied now.
    @Published private(set) var collecting = 0
    /// What the camera has said about itself.
    @Published private(set) var camera = CameraStatus()
    /// Newest first.
    @Published private(set) var photos: [Photo] = []
    /// The newest photo, large enough to lay over the live view.
    @Published private(set) var lastPhotoImage: CGImage?
    @Published private(set) var reviewed: Photo?
    @Published private(set) var reviewImage: CGImage?
    @Published private(set) var isZoomed = false
    static let zoomFactor = 5.0
    /// The middle of the magnified part, as fractions of the whole picture.
    @Published private(set) var zoomCenter = CGPoint(x: 0.5, y: 0.5)
    /// Whether the shutter is being held for a burst.
    @Published private(set) var isHolding = false
    /// Whether the list of sets is open.
    @Published var isChoosingSet = false
    /// Settings on their way to the camera, shown at once so that a dial never lags.
    @Published private var wanted: [CameraSetting: SettingValue] = [:]
    private(set) var timings = Timings()
    @Published private(set) var isShooting = false
    @Published private(set) var recordingSince: Date?
    @Published private(set) var isSwitchingMovie = false
    @Published private(set) var problem: String? {
        didSet { canSkipFocus = false }
    }
    /// True after a photo failed because the camera could not focus.
    @Published private(set) var canSkipFocus = false
    @Published private(set) var link: (name: String, isFast: Bool)?

    /// Every photo the camera has ever taken, as written in the newest copied one.
    @Published private(set) var photoTotal: UInt32?
    @Published private(set) var isReadingShutterCount = false

    let shoots = ShootBook()
    let lightroom = LightroomLink()
    let marks = MarkBook()
    let focus = FocusControl()
    let series = SeriesControl()
    let neutral = NeutralPicker()
    let client = ClientReview()
    let codes = CodeReader()
    let copies = SecondCopies()
    /// Copies photos that are already on the card.
    private(set) lazy var importer = ImportModel(shoots: shoots, lightroom: lightroom)
    /// Which of the two sets of marking buttons is over the photo.
    @Published private(set) var markSet: Int?
    /// The photo being looked at and its neighbors, ready to show.
    private var opened: [URL: CGImage] = [:]

    private let finder = CameraFinder()
    private var demo: SimulatedCamera?
    private var session: (any RemoteCamera)?
    private var work: [Task<Void, Never>] = []
    private var shutterTimes: [ContinuousClock.Instant] = []
    private var hasStarted = false
    /// Photos the camera has announced that are not on the Mac yet. They outlive a lost connection.
    private var toCopy: [WaitingPhoto] = [] {
        didSet {
            let count = toCopy.count { $0.isCollected }
            if count != collecting { collecting = count }
        }
    }
    private var copier: Task<Void, Never>?
    private var isCopying = false
    private var connectedAt = ContinuousClock.now
    /// How often the connection was started again since it last worked for a while.
    private var reconnects = 0
    private var lost: (camera: String, session: any RemoteCamera)?
    /// Set until the photos that were taken without the cable are found.
    private var lostAt: Date?
    private var isLiveViewResting = false
    private var liveViewSwitch: Task<Void, Never>?
    /// The photos that were copied while shooting, by the camera's own names.
    private var shotNames: Set<String> = []
    private var notes: [String] = []
    private var sending: Set<CameraSetting> = []
    private var seriesFolders: SeriesFolders?
    private var hold: Task<Void, Never>?
    private var holdEnd: Task<Void, Never>?
    private var holdEnded = ContinuousClock.now - .seconds(60)
    private var zoomMove: Task<Void, Never>?
    /// The assistants that are drawn into the live view.
    var tools = ImageTools()
    var usesAutofocus = true

    var isConnected: Bool { cameraName != nil }
    /// The camera, for the parts of the app that talk to it themselves.
    var remote: (any RemoteCamera)? { isConnected ? session : nil }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        focus.model = self
        client.model = self
        codes.model = self
        copies.start(importer, shoots)
        lightroom.start()
        if let shoot = shoots.current { loadPhotos(of: shoot) }
        importer.onOpen = { [weak self] isOpen in self?.restLiveView(isOpen) }
        importer.onListed = { [weak self] files in self?.collectMissed(from: files) }
        importer.onCopied = { [weak self] shoot in
            if shoot.folder == self?.shoots.current?.folder { self?.loadPhotos(of: shoot) }
        }
        finder.onStatus = { [weak self] text in MainActor.assumeIsolated { self?.status = text } }
        finder.onConnect = { [weak self] name, driver in
            MainActor.assumeIsolated { self?.connect(name, driver) }
        }
        finder.onDisconnect = { [weak self] in
            MainActor.assumeIsolated { self?.disconnected() }
        }
        finder.onOpenFailed = { [weak self] error in MainActor.assumeIsolated { self?.reconnect(after: error) } }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--demo") {
            startDemo()
        } else {
            finder.start()
            importer.watchCards()
        }
        // A folder that stands in for a memory card, for trying the import without one.
        if let index = arguments.firstIndex(of: "--card"), arguments.indices.contains(index + 1) {
            importer.openFolder(URL(fileURLWithPath: arguments[index + 1], isDirectory: true), isDemo: true)
        }
    }

    func startDemo() {
        guard session == nil else { return }
        let camera = SimulatedCamera(photo: DemoPicture.jpeg(width: 3000, phase: 0), frame: DemoPicture.jpeg(width: 960, phase: 0))
        demo = camera
        connect("Demo camera", .demo(camera))
        Task.detached { [importer] in
            await camera.insertCard(DemoPicture.card())
            // About as long as a large photo takes over a fast cable, so an import can be watched and stopped.
            await camera.setReadDelay(.milliseconds(100))
            // Drawing the card takes longer than connecting, so it may have looked empty at first.
            await importer.read()
            var phase = 0.0
            while true {
                phase += 0.02
                let look = await DemoPicture.Look(of: camera, showing: self.camera)
                await camera.setFrame(DemoPicture.jpeg(width: 960, phase: phase, look: look))
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        // To check by eye that the app comes back from a loose cable.
        guard ProcessInfo.processInfo.arguments.contains("--demo-faults") else { return }
        Task.detached {
            var round = 0
            while true {
                try? await Task.sleep(for: .seconds(12))
                await camera.setUnplugged(true)
                try? await Task.sleep(for: .seconds(2))
                round += 1
                await camera.shootUnplugged(name: String(format: "ALONE%03d.JPG", round), taken: CameraClock.now)
                try? await Task.sleep(for: .seconds(2))
                await camera.setUnplugged(false)
            }
        }
    }

    private func connect(_ name: String, _ driver: CameraDriver) {
        guard session == nil else { return }
        // The camera may still have settings that were changed over the lost connection.
        let session = driver.connect(lost?.camera == name ? lost?.session : nil)
        self.session = session
        connectedAt = .now
        status = "Starting \(name)…"
        problem = nil
        let began = ContinuousClock.now
        work.append(Task {
            do {
                try await session.open()
                timings.add(.connect, since: began)
                camera = await session.status
                notes = await session.notes
                cameraName = name
                link = driver.isDemo ? nil : USBLink.camera(from: driver.brand)
                status = "Connected"
                lastFrame = nil
                do {
                    if !isLiveViewResting { try await session.startLiveView() }
                } catch where !CameraError.isLinkLost(error) && !(error is CancellationError) {
                    problem = "Live view did not start. \(error.localizedDescription)"
                }
                work.append(Task { await self.watchLiveView(session, since: began) })
                work.append(Task { await self.watchEvents(session) })
                copyWaiting(from: session)
                importer.connect(session, camera: name, isDemo: driver.isDemo)
            } catch {
                await recover(session, from: error)
            }
        })
    }

    // MARK: Loops

    private func watchLiveView(_ session: any RemoteCamera, since began: ContinuousClock.Instant) async {
        var previous: ContinuousClock.Instant?
        var faults = 0
        while !Task.isCancelled {
            do {
                if isLiveViewResting {
                    previous = nil
                    try await Task.sleep(for: .milliseconds(100))
                    continue
                }
                guard let news = try await session.liveFrame() else {
                    try await Task.sleep(for: .milliseconds(5))
                    continue
                }
                faults = 0
                let probe = live.probe
                guard let shown = await Self.draw(news.jpeg, with: tools, probe: probe) else { continue }
                live.histogram = shown.1
                live.patch = shown.2
                live.count += 1
                live.focus = news.focus
                live.jpeg = news.jpeg
                frame = shown.0
                if let previous { timings.add(.frameGap, since: previous) } else { timings.add(.firstFrame, since: began) }
                previous = .now
            } catch {
                if CameraError.isLinkLost(error) { return await recover(session, from: error) }
                // A camera that shows a menu or records a movie can refuse for a while.
                faults += 1
                previous = nil
                if faults == 10 {
                    frame = nil
                    problem = "Live view stopped. It returns by itself once the camera allows it. \(error.localizedDescription)"
                }
                try? await Task.sleep(for: .milliseconds(faults < 10 ? 200 : 1000))
            }
        }
    }

    /// The cable carries either live view or photos, so importing goes faster without it.
    private func restLiveView(_ rests: Bool) {
        isLiveViewResting = rests
        guard let session, isConnected else { return }
        if rests { isZoomed = false }
        let previous = liveViewSwitch
        liveViewSwitch = Task {
            await previous?.value
            do {
                if rests { await session.stopLiveView() } else { try await session.startLiveView() }
            } catch {
                problem = "Live view did not start again. \(error.localizedDescription)"
            }
        }
    }

    private func watchEvents(_ session: any RemoteCamera) async {
        var lastKeepAwake = ContinuousClock.now
        var faults = 0
        while !Task.isCancelled {
            do {
                try await session.pollEvents()
                let latest = await session.status
                if latest != camera { camera = latest }
                enqueue(await session.takePendingObjects(), from: session)
                if await session.isShuttingDown { return await forget(session, "The camera turned itself off.") }
                if ContinuousClock.now - lastKeepAwake > .seconds(10) {
                    lastKeepAwake = .now
                    try await session.keepAwake()
                }
                faults = 0
                try await Task.sleep(for: .milliseconds(20))
            } catch {
                faults += 1
                if CameraError.isLinkLost(error) || faults == 15 { return await recover(session, from: error) }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    /// Copies in the background, so settings and live view stay responsive. The
    /// smallest file goes first: with RAW+JPEG, the picture shows sooner.
    private func enqueue(_ objects: [CameraObject], from session: any RemoteCamera) {
        if let movie = objects.last(where: \.isMovie) {
            problem = "\(movie.fileName) stays on the memory card. Detent copies photos only."
        }
        let objects = objects.filter { !$0.isMovie }
        guard !objects.isEmpty else { return }
        // Numbers follow the order the photos were taken in, not the order they are copied in.
        let places = objects.map { ($0, shoots.place(for: $0.fileName, camera: cameraName, group: seriesFolders?.folder(for: $0.fileName))) }
        for (object, place) in places.sorted(by: { $0.0.size < $1.0.size }) {
            toCopy.append(WaitingPhoto(object: object, place: place, camera: cameraName))
        }
        copyWaiting(from: session)
    }

    /// Photos taken with the camera's own button while the cable was out follow in the order they were taken.
    private func collectMissed(from card: [CardFile]) {
        guard let since = lostAt, let session, lost?.camera == cameraName else { return }
        lostAt = nil
        let waiting = Set(toCopy.map(\.object.fileName))
        let missed = MissedPhotos.find(on: card, shot: shotNames, lostAt: since) { waiting.contains($0.name) || importer.isKnown($0) }
        guard !missed.isEmpty else { return }
        // After a long break they may belong to another shoot, and that is for the photographer to say.
        guard CameraClock.now.timeIntervalSince(since) < 1800, missed.count <= 200 else {
            problem = "\(missed.count) photos were taken without the cable. Choose Import from Camera to sort them."
            return
        }
        for file in missed {
            toCopy.append(WaitingPhoto(object: file.object, place: shoots.place(for: file.name, camera: cameraName), camera: cameraName, isCollected: true))
        }
        copyWaiting(from: session)
    }

    private func copyWaiting(from session: any RemoteCamera) {
        guard !isCopying, self.session === session, toCopy.contains(where: { $0.camera == cameraName }) else { return }
        isCopying = true
        let camera = cameraName
        let previous = copier
        copier = Task {
            // The last photo of a lost connection may still be on its way to the disk.
            await previous?.value
            while self.session === session, let next = toCopy.first(where: { $0.camera == camera }) {
                guard await copy(next, from: session) else { return }
            }
            if self.session === session { isCopying = false }
        }
    }

    /// - Returns: false when the connection is gone. The photo then waits for the next one.
    private func copy(_ waiting: WaitingPhoto, from session: any RemoteCamera) async -> Bool {
        let object = waiting.object, place = waiting.place
        let shutter = shutterTimes.isEmpty ? nil : shutterTimes.removeFirst()
        if let shutter { timings.add(.photoAnnounced, since: shutter) }
        let began = ContinuousClock.now
        for attempt in 1...3 {
            do {
                if waiting.isFromLostConnection, try await !session.stillHas(object) {
                    return giveUp(waiting, because: "The camera did not recognize it after reconnecting.")
                }
                let url = try await PhotoStore.save(object, from: session, in: place.folder, as: place.fileName)
                describe(url, in: place.shoot)
                toCopy.removeAll { $0.id == waiting.id }
                let seconds = (ContinuousClock.now - began) / .seconds(1)
                if let shutter { timings.add(.photoSaved, since: shutter) }
                timings.add(.downloadRate, Double(object.size) / 1_000_000 / seconds)
                // The photo is safe by now, whatever the camera answers.
                try? await session.confirmStored(object)
                shotNames.insert(object.fileName)
                importer.remember(object, copy: url)
                send(url, to: place.shoot)
                copies.add(url, of: place.shoot)
                await show(url, in: place)
                return true
            } catch {
                guard self.session === session else { return false }
                if CameraError.isLinkLost(error) {
                    await recover(session, from: error)
                    return false
                }
                if attempt == 3 { return giveUp(waiting, because: error.localizedDescription) }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        return true
    }

    private func giveUp(_ waiting: WaitingPhoto, because reason: String) -> Bool {
        toCopy.removeAll { $0.id == waiting.id }
        let place = waiting.object.isHeldForHost ? "It was only in the camera's memory." : "It is still on the memory card."
        problem = "\(waiting.object.fileName) was not copied. \(place) \(reason)"
        return true
    }

    private func describe(_ url: URL, in shoot: Shoot?) {
        guard let shoot, let notes = shoot.notes else { return }
        do {
            if let sidecar = try notes.write(beside: url, in: shoot) { copies.add(sidecar, of: shoot) }
        } catch {
            problem = "\(url.lastPathComponent) is saved, but its copyright and caption are not. \(error.localizedDescription)"
        }
    }

    private func send(_ url: URL, to shoot: Shoot?) {
        guard let shoot, shoot.sendsToLightroom else { return }
        do {
            try lightroom.send(url, to: shoot)
        } catch {
            problem = "\(url.lastPathComponent) is saved, but was not sent to Lightroom. \(error.localizedDescription)"
        }
    }

    private func show(_ url: URL, in place: Place) async {
        // A RAW and its JPEG can be in different folders, but belong to one set.
        let photo = Photo(name: url.deletingPathExtension().lastPathComponent, folder: ShootFiles.setFolder(of: url),
                          files: [url], shoot: place.shoot)
        // The second half of a pair may arrive after the photo was marked.
        if !marks[photo].isEmpty { sendMarks(of: photo) }
        if let index = photos.firstIndex(where: { $0.id == photo.id }) {
            photos[index].files.append(url)
        } else {
            photos.insert(photo, at: 0)
        }
        guard let data = await Self.read(url) else { return }
        if let total = session?.shotsTaken(inPhoto: data) { photoTotal = total }
        // The RAW of a pair comes second and shows the same picture.
        guard let index = photos.firstIndex(where: { $0.id == photo.id }), photos[index].preview == nil,
              let large = await Self.decode(data, maxPixels: 1600) else { return }
        lastPhotoImage = large
        let small = await Self.shrink(large, to: 420)
        if let index = photos.firstIndex(where: { $0.id == photo.id }) { photos[index].preview = small }
    }

    // MARK: Looking at photos

    func review(_ photo: Photo) {
        reviewed = photo
        reviewImage = opened[photo.id] ?? photo.preview
        Task {
            guard let image = await open(photo) else {
                if reviewed?.id == photo.id { problem = "\(photo.name) could not be opened. It may have been moved." }
                return
            }
            guard reviewed?.id == photo.id else { return }
            reviewImage = image
            // The next key press should not have to wait.
            let nearby = [1, -1].compactMap { neighbor(of: photo, $0) }
            opened = opened.filter { id, _ in id == photo.id || nearby.contains { $0.id == id } }
            for photo in nearby { _ = await open(photo) }
        }
    }

    private func open(_ photo: Photo) async -> CGImage? {
        if let ready = opened[photo.id] { return ready }
        // The JPEG of a pair opens faster than the RAW.
        let file = photo.files.first { ["jpg", "jpeg"].contains($0.pathExtension.lowercased()) } ?? photo.files[0]
        guard let data = await Self.read(file), let image = await Self.decode(data, maxPixels: 3000) else { return nil }
        opened[photo.id] = image
        return image
    }

    private func neighbor(of photo: Photo, _ offset: Int) -> Photo? {
        guard let index = photos.firstIndex(where: { $0.id == photo.id }), photos.indices.contains(index + offset) else { return nil }
        return photos[index + offset]
    }

    /// Moves along the filmstrip in the order it is shown.
    func reviewNext(_ offset: Int) {
        if let photo = reviewed.flatMap({ neighbor(of: $0, offset) }) { review(photo) }
    }

    func closeReview() {
        reviewed = nil
        reviewImage = nil
        markSet = nil
        opened.removeAll()
    }

    /// Puts four marking buttons over the photo, or takes them away again.
    /// Gives the photo on screen exactly these marks, from the menu bar.
    func mark(_ change: (inout PhotoMarks) -> Void) {
        guard let photo = reviewed else { return }
        var new = marks[photo]
        change(&new)
        save(new, for: photo)
    }

    func mark(_ photo: Photo, _ change: (inout PhotoMarks) -> Void) {
        var new = marks[photo]
        change(&new)
        if new != marks[photo] { save(new, for: photo) }
    }

    func toggleMarking(_ set: Int) {
        if markSet == set { return markSet = nil }
        guard let photo = reviewed ?? photos.first else { return }
        markSet = set
        if reviewed == nil { review(photo) }
    }

    func press(_ button: MarkButton) {
        guard let photo = reviewed else { return }
        switch button.kind {
        case .next: return reviewNext(1)
        case .previous: return reviewNext(-1)
        default: break
        }
        save(button.apply(to: marks[photo]), for: photo)
        if button.movesOn { reviewNext(1) }
    }

    private func save(_ new: PhotoMarks, for photo: Photo) {
        do {
            try marks.set(new, for: photo)
        } catch {
            problem = "The mark is not saved. \(error.localizedDescription)"
        }
        sendMarks(of: photos.first { $0.id == photo.id } ?? photo)
    }

    private func sendMarks(of photo: Photo) {
        guard photo.shoot?.sendsToLightroom == true else { return }
        do {
            for file in photo.files { try lightroom.mark(file, with: marks[photo]) }
        } catch {
            problem = "The marks of \(photo.name) were not sent to Lightroom. \(error.localizedDescription)"
        }
    }

    /// Shows the photos a shoot already has, so that marking can go on another time.
    private func loadPhotos(of shoot: Shoot) {
        Task {
            let found = await Self.files(of: shoot)
            guard shoots.current?.folder == shoot.folder else { return }
            let known = Set(photos.map(\.id))
            photos += found.map { files in
                Photo(name: files[0].deletingPathExtension().lastPathComponent, folder: ShootFiles.setFolder(of: files[0]),
                      files: files, shoot: shoot)
            }.filter { !known.contains($0.id) }
        }
    }

    /// Small pictures are made when they come into view, and dropped again in a long shoot.
    func loadPreview(of photo: Photo) async {
        guard photo.preview == nil,
              let file = photo.files.first(where: { ["jpg", "jpeg"].contains($0.pathExtension.lowercased()) }) ?? photo.files.first,
              let data = await Self.read(file), !Task.isCancelled,
              let large = await Self.decode(data, maxPixels: 420),
              let index = photos.firstIndex(where: { $0.id == photo.id }), photos[index].preview == nil else { return }
        photos[index].preview = large
    }

    func dropPreview(of photo: Photo) {
        guard photos.count > 300, let index = photos.firstIndex(where: { $0.id == photo.id }) else { return }
        photos[index].preview = nil
    }

    func showFolder() {
        if let newest = photos.first {
            NSWorkspace.shared.activateFileViewerSelecting(newest.files)
        } else {
            let folder = shoots.current?.setFolder ?? shoots.root
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        }
    }

    func dismissProblem() { problem = nil }

    // MARK: Actions

    func startShoot(_ shoot: Shoot) {
        if shoot.folder != shoots.current?.folder {
            closeReview()
            photos.removeAll()
            lastPhotoImage = nil
            loadPhotos(of: shoot)
        }
        shoots.start(shoot)
    }

    /// What Space does: takes a photo, starts the series, or stops it.
    func pressShutter(autofocus: Bool? = nil) {
        // The camera is changing over to movies or back.
        guard !isSwitchingMovie else { return }
        if camera.isRecording { return toggleMovie() }
        if series.isRunning { return series.stop() }
        if series.plan.isJustOnePhoto { takePhoto(autofocus: autofocus) } else { startSeries(autofocus: autofocus) }
    }

    private func startSeries(autofocus: Bool?) {
        guard let session, isConnected, !isShooting, !focus.isMoving else { return }
        if let reason = series.plan.problem(on: camera) {
            problem = "The series did not start. \(reason)"
            return
        }
        problem = nil
        closeReview()
        let plan = series.plan
        let kind = [SeriesPlan.Shot.stack: "Stack", .bracket: "Bracket"][plan.shot]
        seriesFolders = kind.flatMap {
            plan.ownFolders.contains(plan.shot) ? SeriesFolders(kind: $0, size: plan.photosInRound, in: shoots.folder) : nil
        }
        series.run(on: session, autofocus: autofocus ?? usesAutofocus) { [weak self] last, fault in
            guard let self else { return }
            seriesFolders?.limit = last.taken
            if self.session !== session {
                if last.taken != plan.photos { problem = "The series stopped after \(last.taken) photos, because the connection was lost." }
            } else if let fault {
                problem = "The series stopped after \(last.taken) photos. \(fault.localizedDescription)"
            } else if last.unfocused > 0 {
                problem = "\(last.unfocused) of \(last.taken) photos were taken although the camera could not focus."
            }
        }
    }

    /// In a continuous drive mode the camera fires for as long as the shutter is held.
    private var holdsForBurst: Bool { !camera.isRecording && camera.isContinuous && series.plan.isJustOnePhoto && !series.isRunning }

    /// - Returns: false when holding means nothing now, and a press should take one photo.
    @discardableResult
    func shutterHeld(autofocus: Bool? = nil) -> Bool {
        guard holdsForBurst, let session, isConnected, !isShooting, !isSwitchingMovie else { return false }
        isShooting = true
        isHolding = true
        problem = nil
        closeReview()
        hold = Task {
            do {
                try await session.holdShutter(autofocus: autofocus ?? usesAutofocus)
            } catch {
                problem = "No photo was taken. \(error.localizedDescription)"
                canSkipFocus = error as? CameraError == .notFocused
            }
        }
        // A key that never comes up must not fill the card.
        holdEnd = Task {
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { shutterLetGo() }
        }
        return true
    }

    func shutterLetGo() {
        guard isHolding, let session else { return }
        isHolding = false
        holdEnded = .now
        holdEnd?.cancel()
        Task {
            await hold?.value
            await session.letGo()
            notes = await session.notes
            isShooting = false
        }
    }

    /// A click also comes after a hold, which has already taken its photos.
    func shutterClicked() {
        if isHolding || ContinuousClock.now - holdEnded < .milliseconds(300) { return }
        if !shutterHeld() { return pressShutter() }
        // Pressed without a hand on it, as VoiceOver does: one short press.
        shutterLetGo()
    }

    func report(_ problem: String) { self.problem = problem }

    /// - Parameter autofocus: nil follows the user's choice.
    func takePhoto(autofocus: Bool? = nil) {
        guard let session, isConnected, !isShooting, !camera.isRecording, !isSwitchingMovie else { return }
        isShooting = true
        problem = nil
        closeReview()
        let began = ContinuousClock.now
        shutterTimes = [began]
        Task {
            do {
                try await session.takePhoto(autofocus: autofocus ?? usesAutofocus)
                timings.add(.shutter, since: began)
            } catch {
                shutterTimes.removeAll()
                problem = "No photo was taken. \(error.localizedDescription)"
                canSkipFocus = error as? CameraError == .notFocused
            }
            notes = await session.notes
            isShooting = false
        }
    }

    var canRecord: Bool { isConnected && camera.abilities.contains(.movie) && !series.isRunning && !isShooting && !isSwitchingMovie }

    func toggleMovie() {
        guard let session, canRecord else { return }
        isSwitchingMovie = true
        problem = nil
        closeReview()
        let stops = camera.isRecording
        Task {
            do {
                if stops { try await session.stopMovie() } else { try await session.startMovie() }
                recordingSince = stops ? nil : .now
            } catch {
                problem = stops ? "The camera did not stop recording. Stop it with its own button. \(error.localizedDescription)"
                    : "The camera did not start recording. \(error.localizedDescription)"
            }
            if self.session === session { camera = await session.status }
            isSwitchingMovie = false
        }
    }

    /// What a control should show: the value on its way, or else the camera's own.
    func value(of setting: CameraSetting) -> SettingValue? { wanted[setting] ?? camera.values[setting] }

    /// A fast drag asks for many values. Only the newest is sent once the camera has taken the last.
    func set(_ setting: CameraSetting, to value: SettingValue) {
        guard let session, isConnected else { return }
        wanted[setting] = value
        guard sending.insert(setting).inserted else { return }
        work.append(Task {
            defer {
                sending.remove(setting)
                wanted[setting] = nil
            }
            do {
                while let next = wanted[setting] {
                    let began = ContinuousClock.now
                    try await session.set(setting, to: next)
                    timings.add(.setting, since: began)
                    // The camera confirms with an event. Without one, its own value counts.
                    while wanted[setting] == next, camera.values[setting] != next,
                          ContinuousClock.now - began < .milliseconds(500) {
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    if wanted[setting] == next { break }
                }
            } catch is CancellationError {
            } catch {
                problem = "\(setting.title) was not changed. \(error.localizedDescription)"
            }
        })
    }

    /// Empty when only the camera's own dial can change the mode.
    var shootingModes: [SettingValue] { camera.choices[.mode] ?? [] }

    func toggleZoom() { Task { await zoom(!isZoomed, at: focus.lastPlace) } }

    /// - Parameter place: what to magnify, as fractions of the whole picture. Nil is the middle.
    func zoom(_ zooms: Bool, at place: CGPoint?) async {
        guard let session, isConnected else { return }
        let center = Self.zoomCenter(near: place ?? CGPoint(x: 0.5, y: 0.5))
        do {
            try await session.zoom(zooms ? Int(Self.zoomFactor) : 1, center: zooms ? center : nil)
            if zooms { zoomCenter = center }
            isZoomed = zooms
        } catch {
            problem = "This camera did not zoom its live view. \(error.localizedDescription)"
        }
    }

    /// Moves the magnified part. A fast drag sends only the newest place.
    func moveZoom(to place: CGPoint) {
        guard let session, isZoomed else { return }
        zoomCenter = Self.zoomCenter(near: place)
        guard zoomMove == nil else { return }
        zoomMove = Task {
            var sent: CGPoint?
            while isZoomed, sent != zoomCenter, self.session === session {
                sent = zoomCenter
                try? await session.zoom(Int(Self.zoomFactor), center: zoomCenter)
            }
            zoomMove = nil
        }
    }

    /// The magnified part cannot go past the edge.
    private static func zoomCenter(near place: CGPoint) -> CGPoint {
        let edge = 0.5 / zoomFactor
        return CGPoint(x: min(max(place.x, edge), 1 - edge), y: min(max(place.y, edge), 1 - edge))
    }

    var canRequestShutterCount: Bool {
        isConnected && !isReadingShutterCount && camera.abilities.contains(.shutterCount)
    }

    func readShutterCount() {
        guard let session, canRequestShutterCount else { return }
        isReadingShutterCount = true
        Task {
            do {
                try await session.requestShutterCount()
                camera = await session.status
            } catch {
                problem = "The camera did not give its shutter count. \(error.localizedDescription)"
            }
            isReadingShutterCount = false
        }
    }

    /// Gives the camera many settings in the order they depend on each other.
    /// - Returns: the ones it does not have, or has only nearly.
    func recall(_ values: [CameraSetting: SettingValue]) async -> [CameraSetting] {
        guard let session, isConnected, !series.isRunning else { return Array(values.keys) }
        do {
            return try await CameraRecall.apply(values, to: session)
        } catch {
            if self.session === session { problem = "The camera settings were not brought back. \(error.localizedDescription)" }
            return []
        }
    }

    /// For pickers. Nil is a value that the camera does not offer.
    func choice(of setting: CameraSetting) -> Binding<SettingValue?> {
        Binding(get: { self.value(of: setting) }, set: { if let new = $0 { self.set(setting, to: new) } })
    }

    /// Moves a setting along the list of values the camera offers.
    func step(_ setting: CameraSetting, by offset: Int) {
        guard let choices = camera.choices[setting], let value = value(of: setting),
              let index = choices.firstIndex(of: value) else { return }
        let target = min(max(index + offset, 0), choices.count - 1)
        if target != index { set(setting, to: choices[target]) }
    }

    func copyReport() {
        NSPasteboard.general.clearContents()
        var lines = [cameraName ?? "No camera", "Connection: \(link?.name ?? "unknown")"] + notes
        lines.append("Shutter count: \(camera.shutterCount.map { "\($0)" } ?? "not given"), photo file: \(photoTotal.map(String.init) ?? "not given")")
        lines += CameraSetting.allCases.map { setting in
            "\(setting.title): \(camera.values[setting]?.name ?? "not given"), \(camera.choices[setting]?.count ?? 0) choices"
        }
        NSPasteboard.general.setString((lines + [timings.report]).joined(separator: "\n"), forType: .string)
    }

    // MARK: Ending

    /// Returns the camera to normal before the app quits.
    func shutDown() async {
        let session = self.session
        await importer.finish()
        client.stopSharing()
        cancelWork()
        await copies.finish()
        await session?.close()
        finder.closeCamera()
    }

    /// Starts the connection again after a fault, without anyone touching the cable.
    private func recover(_ session: any RemoteCamera, from error: any Error) async {
        // Several tasks notice the same fault. The first one handles it.
        guard self.session === session else { return }
        if ContinuousClock.now - connectedAt > .seconds(5) { reconnects = 0 }
        await forget(session, "Reconnecting to the camera…")
        // A camera that still answers can be left in a good state first.
        if !CameraError.isLinkLost(error) { await session.close() }
        reconnect(after: error)
    }

    private func reconnect(after error: any Error) {
        guard session == nil else { return }
        reconnects += 1
        let wait = min(pow(2, Double(reconnects - 1)), 8)
        if let demo {
            status = "Reconnecting to the camera…" + waitingNote
            Task {
                try? await Task.sleep(for: .seconds(wait))
                connect("Demo camera", .demo(demo))
            }
            return
        }
        if reconnects <= 6, finder.reopen(after: wait) {
            status = "Reconnecting to the camera…" + waitingNote
            return
        }
        finder.closeCamera()
        reconnects = 0
        status = "Connection lost. Unplug the camera and plug it in again." + waitingNote
        problem = error.localizedDescription
    }

    private static let unplugged = "Check the cable. You can go on shooting onto the card, and Detent copies those photos later."

    private func disconnected() {
        reconnects = 0
        guard let session else {
            status = Self.unplugged + waitingNote
            return
        }
        Task { await forget(session, Self.unplugged) }
    }

    /// Lets go of a connection, but keeps what the next one needs.
    private func forget(_ session: any RemoteCamera, _ message: String) async {
        let camera = cameraName
        lastFrame = frame ?? lastFrame
        for index in toCopy.indices { toCopy[index].isFromLostConnection = true }
        reset(message + waitingNote)
        guard let camera else { return }
        lostAt = lostAt ?? CameraClock.now
        lost = (camera, session)
    }

    private var waitingNote: String {
        switch toCopy.count {
        case 0: ""
        case 1: " 1 photo is copied when the camera is back."
        default: " \(toCopy.count) photos are copied when the camera is back."
        }
    }

    private func reset(_ message: String) {
        cancelWork()
        importer.disconnect()
        cameraName = nil
        link = nil
        frame = nil
        photoTotal = nil
        isReadingShutterCount = false
        isZoomed = false
        camera = CameraStatus()
        isShooting = false
        recordingSince = nil
        isHolding = false
        holdEnd?.cancel()
        series.stop()
        focus.reset()
        neutral.isPicking = false
        isCopying = false
        status = message
    }

    private func cancelWork() {
        work.forEach { $0.cancel() }
        work.removeAll()
        shutterTimes.removeAll()
        session = nil
    }

    nonisolated private static func files(of shoot: Shoot) async -> [[URL]] { ShootFiles.photos(in: shoot) }

    nonisolated private static func read(_ url: URL) async -> Data? {
        try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    /// Unpacks a live view picture and draws the assistants into it.
    nonisolated private static func draw(_ jpeg: Data, with tools: ImageTools, probe: CGPoint?) async -> (CGImage, Histogram, Patch?)? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = canvas(width: image.width, height: image.height, space: image.colorSpace) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let memory = context.data else { return nil }
        let count = image.width * image.height * 4
        let pixels = UnsafeMutableBufferPointer(start: memory.bindMemory(to: UInt8.self, capacity: count), count: count)
        // Measured before the assistants change the colors.
        let patch = probe.map { LiveImage.patch(at: ($0.x, $0.y), in: pixels, width: image.width, height: image.height) }
        let histogram = LiveImage.apply(tools, to: pixels, width: image.width, height: image.height)
        return context.makeImage().map { ($0, histogram, patch) }
    }

    nonisolated private static func shrink(_ image: CGImage, to size: Int) async -> CGImage? {
        let scale = min(1, Double(size) / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        guard let context = canvas(width: width, height: height, space: image.colorSpace) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Red, green, blue and an unused byte. Falls back to sRGB for a grayscale or unknown picture.
    nonisolated private static func canvas(width: Int, height: Int, space: CGColorSpace?) -> CGContext? {
        let color = space.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                         space: color, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }

    nonisolated private static func decode(_ data: Data, maxPixels: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        func thumbnail(_ creation: CFString) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
                creation: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ] as CFDictionary)
        }
        // The camera's own thumbnail is quick, but can be tiny with black bars.
        if let ready = thumbnail(kCGImageSourceCreateThumbnailFromImageIfAbsent),
           max(ready.width, ready.height) >= maxPixels { return ready }
        return thumbnail(kCGImageSourceCreateThumbnailFromImageAlways)
    }
}

/// A photo that the camera has announced and that is not on the Mac yet.
private struct WaitingPhoto: Identifiable {
    let id = UUID()
    let object: CameraObject
    let place: Place
    let camera: String?
    /// The camera's name for the photo may have changed since, so it is checked first.
    var isFromLostConnection = false
    /// Taken with the camera's own button while the cable was out.
    var isCollected = false
}
