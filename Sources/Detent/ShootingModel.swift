import AppKit
import CameraSimulator
import CanonPTP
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
}

@MainActor
final class ShootingModel: ObservableObject {
    @Published private(set) var status = "Connect the camera by USB and turn it on."
    @Published private(set) var cameraName: String?
    /// The picture changes 28 times a second, so only the views that draw it follow it.
    let live = LivePicture()
    @Published private(set) var hasFrame = false
    private(set) var frame: CGImage? {
        get { live.frame }
        set {
            live.frame = newValue
            if hasFrame != (newValue != nil) { hasFrame = newValue != nil }
        }
    }
    @Published private(set) var state = CameraState()
    /// Newest first.
    @Published private(set) var photos: [Photo] = []
    /// The newest photo, large enough to lay over the live view.
    @Published private(set) var lastPhotoImage: CGImage?
    @Published private(set) var reviewed: Photo?
    @Published private(set) var reviewImage: CGImage?
    @Published private(set) var isZoomed = false
    /// Whether the list of sets is open.
    @Published var isChoosingSet = false
    /// Settings on their way to the camera, shown at once so that a dial never lags.
    @Published private var wanted: [CanonProperty: UInt32] = [:]
    private(set) var timings = Timings()
    @Published private(set) var isShooting = false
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
    /// Copies photos that are already on the card.
    private(set) lazy var importer = ImportModel(shoots: shoots, lightroom: lightroom)
    /// Which of the two sets of marking buttons is over the photo.
    @Published private(set) var markSet: Int?
    /// The photo being looked at and its neighbors, ready to show.
    private var opened: [URL: CGImage] = [:]

    private let finder = CameraFinder()
    private var session: CameraSession?
    private var work: [Task<Void, Never>] = []
    private var shutterTimes: [ContinuousClock.Instant] = []
    private var hasStarted = false
    private var lastCopy: Task<Void, Never>?
    private var isLiveViewResting = false
    private var liveViewSwitch: Task<Void, Never>?
    private var openSteps = ""
    private var lastShot = ""
    private var sending: Set<CanonProperty> = []
    /// The assistants that are drawn into the live view.
    var tools = ImageTools()
    var usesAutofocus = true

    var isConnected: Bool { cameraName != nil }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        lightroom.start()
        if let shoot = shoots.current { loadPhotos(of: shoot) }
        importer.onOpen = { [weak self] isOpen in self?.restLiveView(isOpen) }
        importer.onCopied = { [weak self] shoot in
            if shoot.folder == self?.shoots.current?.folder { self?.loadPhotos(of: shoot) }
        }
        finder.onStatus = { [weak self] text in MainActor.assumeIsolated { self?.status = text } }
        finder.onConnect = { [weak self] name, transport in
            MainActor.assumeIsolated { self?.connect(name, transport) }
        }
        finder.onDisconnect = { [weak self] in
            MainActor.assumeIsolated { self?.reset("The camera was disconnected.") }
        }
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
        connect("Demo camera", camera)
        work.append(Task.detached { [importer] in
            await camera.insertCard(DemoPicture.card())
            // About as long as a large photo takes over a fast cable, so an import can be watched and stopped.
            await camera.setReadDelay(.milliseconds(100))
            // Drawing the card takes longer than connecting, so it may have looked empty at first.
            await importer.read()
            var phase = 0.0
            while !Task.isCancelled {
                phase += 0.02
                await camera.setFrame(DemoPicture.jpeg(width: 960, phase: phase))
                try? await Task.sleep(for: .milliseconds(30))
            }
        })
    }

    private func connect(_ name: String, _ transport: any PTPTransport) {
        guard session == nil else { return }
        let session = CameraSession(transport: transport)
        self.session = session
        status = "Starting \(name)…"
        problem = nil
        let began = ContinuousClock.now
        work.append(Task {
            do {
                try await session.open()
                timings.add(.connect, since: began)
                state = await session.state
                openSteps = await session.openSteps
                    .map { "\($0.name) \(Int($0.duration / .milliseconds(1))) ms" }.joined(separator: ", ")
                cameraName = name
                link = transport is USBTransport ? USBLink.canonCamera() : nil
                status = "Connected"
                try await session.startLiveView()
                work.append(Task { await self.watchLiveView(session, since: began) })
                work.append(Task { await self.watchEvents(session) })
                importer.connect(session, camera: name, isDemo: !(transport is USBTransport))
            } catch {
                await fail(error)
            }
        })
    }

    // MARK: Loops

    private func watchLiveView(_ session: CameraSession, since began: ContinuousClock.Instant) async {
        var previous: ContinuousClock.Instant?
        do {
            while !Task.isCancelled {
                if isLiveViewResting {
                    previous = nil
                    try await Task.sleep(for: .milliseconds(100))
                    continue
                }
                guard let jpeg = try await session.liveViewFrame() else {
                    try await Task.sleep(for: .milliseconds(5))
                    continue
                }
                guard let shown = await Self.draw(jpeg, with: tools) else { continue }
                live.histogram = shown.1
                frame = shown.0
                if let previous { timings.add(.frameGap, since: previous) } else { timings.add(.firstFrame, since: began) }
                previous = .now
            }
        } catch {
            await fail(error)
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

    private func watchEvents(_ session: CameraSession) async {
        var lastKeepAwake = ContinuousClock.now
        do {
            while !Task.isCancelled {
                try await session.pollEvents()
                let latest = await session.state
                if latest != state { state = latest }
                enqueue(await session.takePendingObjects(), from: session)
                if await session.isShuttingDown { return reset("The camera turned itself off.") }
                if ContinuousClock.now - lastKeepAwake > .seconds(10) {
                    lastKeepAwake = .now
                    try await session.keepAwake()
                }
                try await Task.sleep(for: .milliseconds(20))
            }
        } catch {
            await fail(error)
        }
    }

    /// Copies in the background, so settings and live view stay responsive. The
    /// smallest file goes first: with RAW+JPEG, the picture shows sooner.
    private func enqueue(_ objects: [CameraObject], from session: CameraSession) {
        // Numbers follow the order the photos were taken in, not the order they are copied in.
        let places = objects.map { ($0, shoots.place(for: $0.fileName, camera: cameraName)) }
        for (object, place) in places.sorted(by: { $0.0.size < $1.0.size }) {
            let previous = lastCopy
            let task = Task {
                await previous?.value
                guard !Task.isCancelled else { return }
                await copy(object, from: session, to: place)
            }
            lastCopy = task
            work.append(task)
        }
    }

    private func copy(_ object: CameraObject, from session: CameraSession, to place: Place) async {
        let shutter = shutterTimes.isEmpty ? nil : shutterTimes.removeFirst()
        if let shutter { timings.add(.photoAnnounced, since: shutter) }
        let began = ContinuousClock.now
        do {
            let url = try await PhotoStore.save(object, from: session, in: place.folder, as: place.fileName)
            let seconds = (ContinuousClock.now - began) / .seconds(1)
            if let shutter { timings.add(.photoSaved, since: shutter) }
            timings.add(.downloadRate, Double(object.size) / 1_000_000 / seconds)
            try await session.confirmStored(object)
            importer.remember(object, copy: url)
            send(url, to: place.shoot)
            await show(url, in: place)
        } catch {
            let place = object.isHeldForHost ? "It was only in the camera's memory." : "It is still on the memory card."
            problem = "\(object.fileName) was not copied. \(place) \(error.localizedDescription)"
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
        if let total = ShutterCount.total(inPhoto: data) { photoTotal = total }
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

    /// - Parameter autofocus: nil follows the user's choice.
    func takePhoto(autofocus: Bool? = nil) {
        guard let session, isConnected, !isShooting else { return }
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
            lastShot = await session.lastShot
            isShooting = false
        }
    }

    /// What a control should show: the value on its way, or else the camera's own.
    func value(of property: CanonProperty) -> UInt32? { wanted[property] ?? state.values[property] }

    /// A fast drag asks for many values. Only the newest is sent once the camera has taken the last.
    func set(_ property: CanonProperty, to value: UInt32) {
        guard let session, isConnected else { return }
        wanted[property] = value
        guard sending.insert(property).inserted else { return }
        work.append(Task {
            defer {
                sending.remove(property)
                wanted[property] = nil
            }
            do {
                while let next = wanted[property] {
                    let began = ContinuousClock.now
                    try await session.set(property, to: next)
                    timings.add(.setting, since: began)
                    // The camera confirms with an event. Without one, its own value counts.
                    while wanted[property] == next, state.values[property] != next,
                          ContinuousClock.now - began < .milliseconds(500) {
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    if wanted[property] == next { break }
                }
            } catch is CancellationError {
            } catch {
                problem = "\(property.title) was not changed. \(error.localizedDescription)"
            }
        })
    }

    /// Empty when only the camera's own dial can change the mode.
    var shootingModes: [UInt32] {
        CanonProperty.shootingModes(offered: state.choices[.exposureMode] ?? [], camera: cameraName ?? "")
    }

    func toggleZoom() {
        guard let session, isConnected else { return }
        let zoom = !isZoomed
        Task {
            do {
                try await session.setZoom(zoom ? 5 : 1)
                isZoomed = zoom
            } catch {
                problem = "This camera did not zoom its live view. \(error.localizedDescription)"
            }
        }
    }

    /// Only EOS R bodies can be asked safely. Others give the count when they connect, or not at all.
    var canRequestShutterCount: Bool {
        isConnected && !isReadingShutterCount && (cameraName?.contains("EOS R") ?? false)
    }

    func readShutterCount() {
        guard let session, canRequestShutterCount else { return }
        isReadingShutterCount = true
        Task {
            do {
                try await session.requestShutterCount()
                state = await session.state
            } catch {
                problem = "The camera did not give its shutter count. \(error.localizedDescription)"
            }
            isReadingShutterCount = false
        }
    }

    /// Moves a setting along the list of values the camera offers.
    func step(_ property: CanonProperty, by offset: Int) {
        guard let choices = state.choices[property], let value = value(of: property),
              let index = choices.firstIndex(of: value) else { return }
        let target = min(max(index + offset, 0), choices.count - 1)
        if target != index { set(property, to: choices[target]) }
    }

    func copyReport() {
        NSPasteboard.general.clearContents()
        var lines = [cameraName ?? "No camera", "Connection: \(link?.name ?? "unknown")", "Connecting: \(openSteps)"]
        let shown = CanonProperty.exposureControls.map { property in
            state.values[property].map { ExposureLabel.text(for: $0, of: property) } ?? "none"
        }
        lines.append("Last shot: \(lastShot.isEmpty ? "none" : lastShot), focus mode \(state.values[.focusMode].map(String.init) ?? "not given")")
        lines.append("Shutter count: \(state.shutterCount.map { "\($0)" } ?? "not given"), photo file: \(photoTotal.map(String.init) ?? "not given")")
        lines.append("Settings: \(shown.joined(separator: ", "))")
        NSPasteboard.general.setString((lines + [timings.report]).joined(separator: "\n"), forType: .string)
    }

    // MARK: Ending

    /// Returns the camera to normal before the app quits.
    func shutDown() async {
        let session = self.session
        await importer.finish()
        cancelWork()
        await session?.close()
        finder.closeCamera()
    }

    private func fail(_ error: Error) async {
        guard !(error is CancellationError), session != nil else { return }
        let session = self.session
        reset("Connection lost. Unplug the camera and plug it in again.")
        problem = error.localizedDescription
        await session?.close()
        finder.closeCamera()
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
        state = CameraState()
        isShooting = false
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
    nonisolated private static func draw(_ jpeg: Data, with tools: ImageTools) async -> (CGImage, Histogram)? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = canvas(width: image.width, height: image.height, space: image.colorSpace) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let memory = context.data else { return nil }
        let count = image.width * image.height * 4
        let pixels = UnsafeMutableBufferPointer(start: memory.bindMemory(to: UInt8.self, capacity: count), count: count)
        let histogram = LiveImage.apply(tools, to: pixels, width: image.width, height: image.height)
        return context.makeImage().map { ($0, histogram) }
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

/// A moving test picture for running without a camera.
enum DemoPicture {
    /// Two days of photos: an evening, then a morning and an afternoon with a long break between them.
    static func card() -> [SimulatedCamera.StoredFile] {
        let day = 86_400.0, today = (CameraClock.now.timeIntervalSince1970 / day).rounded(.down) * day - day
        let flurries: [(start: Double, minutes: Double, count: Int)] = [(-6 * 3600, 70, 14), (8 * 3600, 120, 32), (14.5 * 3600, 120, 26)]
        var number = 0
        var files: [SimulatedCamera.StoredFile] = []
        for flurry in flurries {
            for index in 0..<flurry.count {
                number += 1
                // Uneven steps, as in real life.
                let part = (Double(index) + 0.4 * sin(Double(index) * 2.4)) / Double(flurry.count - 1)
                let picture = jpeg(width: 900, phase: Double(number) * 0.35)
                files.append(.init(name: String(format: "IMG_%04d.JPG", number),
                                   taken: Date(timeIntervalSince1970: (today + flurry.start + max(0, part) * flurry.minutes * 60).rounded()),
                                   data: picture, thumbnail: jpeg(width: 240, phase: Double(number) * 0.35)))
            }
        }
        files.append(.init(name: "MVI_0099.MP4", taken: Date(timeIntervalSince1970: today + 9 * 3600), data: Data(count: 1000)))
        return files
    }

    static func jpeg(width: Int, phase: Double) -> Data {
        let height = width * 2 / 3
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return Data() }
        let w = Double(width), h = Double(height)
        context.setFillColor(CGColor(red: 0.16, green: 0.18, blue: 0.22, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.setFillColor(CGColor(red: 0.95, green: 0.62, blue: 0.3, alpha: 1))
        let size = h * 0.4
        context.fillEllipse(in: CGRect(x: w / 2 + cos(phase) * w * 0.25 - size / 2, y: (h - size) / 2, width: size, height: size))
        guard let image = context.makeImage() else { return Data() }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }
}
