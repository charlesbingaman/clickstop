import AppKit
import Cameras
import CoreImage
import CameraSimulator
import ImageIO
import Ingest
import Library
import LiveTools
import Shoots
import SwiftUI
import Words

/// The live view as it comes in.
@MainActor
final class LivePicture: ObservableObject {
    @Published fileprivate(set) var frame: CGImage?
    /// What is measured: for the drawing with every picture, and for the numbers a few times a second, so that they can be read.
    let chart = ScopeFeed()
    let numbers = ScopeFeed()
    private var lastNumbers = ContinuousClock.now
    fileprivate(set) var focus: [FocusFrame] = []
    /// Where the camera focuses, as parts of the picture on screen.
    var focusAreas: [CGRect] { focus.filter { $0.state != .idle }.map(\.area) }
    /// The newest picture as the camera sent it, without assistants.
    fileprivate(set) var jpeg: Data?
    /// Where to measure the color, as fractions of the picture on screen.
    var probe: CGPoint?
    fileprivate(set) var patch: Patch?
    fileprivate(set) var count = 0

    fileprivate func show(_ reading: ScopeReading?) {
        guard let reading else {
            if chart.reading != nil { (chart.reading, numbers.reading) = (nil, nil) }
            return
        }
        chart.reading = reading
        // At once where something else is measured now.
        guard numbers.reading?.wish != reading.wish || ContinuousClock.now - lastNumbers > .milliseconds(250) else { return }
        (numbers.reading, lastNumbers) = (reading, .now)
    }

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
    @Published private(set) var status = loc("Plug in the camera with a USB cable and turn it on. Clickstop finds it by itself.") {
        didSet { if status != oldValue { log.add(.event, status) } }
    }
    @Published private(set) var cameraName: String? { didSet { stayAwake() } }
    /// The picture changes 28 times a second, so only the views that draw it follow it.
    let live = LivePicture()
    @Published private(set) var hasFrame = false
    /// Why a connected camera shows no live view. It is asked again and again, so this can pass.
    @Published private(set) var liveViewFault: String?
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
    private(set) var camera = CameraStatus() {
        didSet {
            if camera.battery != oldValue.battery { batteryChanged() }
            valuesChanged()
        }
    }
    /// The newest photo, large enough to lay over the live view.
    @Published private(set) var lastPhotoImage: CGImage?
    @Published private(set) var isZoomed = false
    /// What the cameras can do, one step after the other.
    static let zoomFactors = [5.0, 10]
    /// How much larger the magnified part is, or was the last time.
    @Published private(set) var zoomFactor = zoomFactors[0]
    /// Whether the lens is closed to the chosen aperture, to see what will be sharp.
    @Published private(set) var showsDepth = false
    /// The middle of the magnified part, as fractions of the whole picture.
    @Published private(set) var zoomCenter = CGPoint(x: 0.5, y: 0.5)
    /// Whether the shutter is being held for a burst.
    @Published private(set) var isHolding = false
    /// Whether the list of sets is open.
    @Published var isChoosingSet = false
    /// The photo that gets another background, in a copy for the client.
    @Published var previewed: CullItem?
    /// What the export sheet is open for.
    @Published var exported: ExportRequest?
    @Published var showsCameraSettings = false
    /// Settings on their way to the camera, shown at once so that a dial never lags.
    private var wanted: [CameraSetting: SettingValue] = [:] { didSet { valuesChanged() } }
    /// Told of a new shooting mode before the screen is.
    var onMode: (SettingValue, ShootingModel) -> Void = { _, _ in }
    private var mode: SettingValue?
    /// While the glass slides to another mode, the screen waits: it would draw every dial three times over just then, once when the
    /// mode is asked for and twice when the camera has it. The camera itself is told at once.
    var holdsNews = false {
        didSet {
            guard !holdsNews, hasNews else { return }
            hasNews = false
            objectWillChange.send()
        }
    }
    private var hasNews = false
    private(set) var timings = Timings()
    @Published private(set) var isShooting = false
    @Published private(set) var recordingSince: Date? { didSet { stayAwake() } }
    @Published private(set) var isSwitchingMovie = false
    @Published private(set) var problem: String? {
        didSet {
            canSkipFocus = false
            isAboutCopy = false
            if let problem { log.add(.problem, problem) }
        }
    }
    /// True after a photo failed because the camera could not focus.
    @Published private(set) var canSkipFocus = false
    /// Whether the message is about a photo that is still on the card, so that it can offer another try.
    @Published private(set) var isAboutCopy = false
    @Published private(set) var link: USBLink?
    /// Whether the camera on screen, or the last one there, came over Wi-Fi.
    @Published private(set) var isWireless = false
    /// It has not answered for a moment, because the Wi-Fi is weak.
    @Published private(set) var isSilent = false
    private var linkName: String? { link?.name ?? (isWireless ? loc("Wi-Fi") : nil) }

    /// Every photo the camera has ever taken, as written in the newest copied one.
    @Published private(set) var photoTotal: UInt32?
    @Published private(set) var isReadingShutterCount = false

    let log = ActivityLog()
    let shoots = ShootBook()
    let lightroom = LightroomLink()
    let marks: MarkBook
    /// The photos of this shoot, newest first, and the one being looked at.
    let desk: PhotoDesk
    /// Every shoot on the Mac.
    let library: LibraryModel
    let focus = FocusControl()
    let series = SeriesControl()
    let neutral = NeutralPicker()
    let client = ClientReview()
    let phone = PhoneRemote()
    let codes = CodeReader()
    let copies = SecondCopies()
    let space = DriveSpace()
    /// Looks at each new photo and says what has changed on the set.
    let onSet = OnSet()
    let voice = VoiceControl()
    private let awake = Awake()
    /// Copies photos that are already on the card.
    private(set) lazy var importer = ImportModel(shoots: shoots, lightroom: lightroom)

    /// The trial, in the version from the App Store.
    let purchases: Purchases
    /// The camera that is there and may only be connected once the trial has begun or Clickstop is bought.
    @Published private(set) var heldCamera: CameraID?

    private let finder = CameraFinder()
    let wireless = WirelessCameras()
    private var demo: CameraDriver?
    private var session: (any RemoteCamera)?
    private var work: [Task<Void, Never>] = []
    private var shutterTimes: [ContinuousClock.Instant] = []
    private var hasStarted = false
    /// Whether the RAW of a RAW and JPEG pair stays on the memory card.
    @Published var copiesOnlyJPEG = Storage.defaults.bool(forKey: "copiesOnlyJPEG") {
        didSet {
            Storage.defaults.set(copiesOnlyJPEG, forKey: "copiesOnlyJPEG")
            if !copiesOnlyJPEG { copyHeld(rawHold.releaseAll()) }
        }
    }
    private var rawHold = RawHold<WaitingPhoto>()
    /// How often the connection was lost. After that, the camera is asked whether it still knows a file.
    private var losses = 0
    /// Photos the camera has announced that are not on the Mac yet. They outlive a lost connection.
    private var toCopy: [WaitingPhoto] = [] {
        didSet {
            let count = toCopy.count { $0.isCollected }
            if count != collecting { collecting = count }
            if hasOwn(toCopy) != hasOwn(oldValue) { stayAwake() }
        }
    }
    private var copier: Task<Void, Never>?
    private var movieCopier: Task<Void, Never>?
    private var shower: Task<Void, Never>?
    /// Photos that are safe on the Mac and not on screen yet.
    private var toShow = 0
    /// The movies that are not on the Mac yet, with the one on its way.
    private(set) var moviesToCopy = 0
    /// The movie on its way to the Mac.
    @Published private(set) var moviePart: (name: String, percent: Int)? { didSet { if (moviePart == nil) != (oldValue == nil) { stayAwake() } } }
    @Published var copiesMovies = Storage.defaults.object(forKey: "copiesMovies") as? Bool ?? true {
        didSet { Storage.defaults.set(copiesMovies, forKey: "copiesMovies") }
    }
    /// Records what the live view shows.
    let recorder = LiveRecorder()
    private var isCopying = false
    private var connectedAt = ContinuousClock.now
    /// How often the connection was started again since it last worked for a while.
    private var reconnects = 0
    private var awayMessage = ""
    /// The camera on screen, once its connection was lost.
    private var lostCamera: String?
    /// The last connection to each camera that is away. It can have photos that are not stored yet, and the next one follows it.
    private var lostSessions: [CameraID: any RemoteCamera] = [:]
    /// On their way from Wi-Fi to the cable. For a moment they are on neither, and must not be called over Wi-Fi again.
    private var changingOver: Set<CameraID> = []
    /// The camera on screen, also while its connection is being made again.
    private var shown: (name: CameraID, driver: CameraDriver)?
    /// The other cameras that are connected.
    @Published private(set) var others: [SideCamera] = []
    @Published private(set) var isSwitchingCamera = false
    /// Whether the app quits as soon as the last photos are saved.
    /// How many photos are still coming in before the app quits.
    @Published private(set) var finishing: Int?
    /// Files that could not be copied and are only on a memory card, until they are imported or the note is closed.
    @Published private(set) var notCopied: [NotCopied] = []
    struct NotCopied {
        let name: String, size: Int
        /// What another try needs. A movie has none.
        fileprivate var photo: WaitingPhoto?
        /// The camera did not keep it, so it is only in Clickstop's memory.
        var isOnlyHere = false
    }
    /// From then on the app takes no more photos.
    private var isQuitting = false
    private var coming = ComingPhotos()
    /// Whether one press of the shutter is for all cameras.
    @Published var firesAll = false
    private var sideFaults: [CameraID: Int] = [:]
    /// Set until the photos that were taken without the cable are found.
    private var lostAt: Date?
    private var isLiveViewResting = false
    private var liveViewSwitch: Task<Void, Never>?
    /// The photos that were copied while shooting, by the camera's own names.
    private var shotNames = RecentNames()
    private var notes: [String] = []
    private var sending: Set<CameraSetting> = []
    private var seriesFolders: SeriesFolders?
    private var hold: Task<Void, Never>?
    private var holdEnd: Task<Void, Never>?
    private var holdEnded = ContinuousClock.now - .seconds(60)
    private var zoomMove: Task<Void, Never>?
    /// The assistants that are drawn into the live view.
    var tools = ImageTools()
    /// What the histogram shows, or nil while no one sees it. Then nothing is measured.
    var scopes: LiveScopes? { didSet { if scopes == nil { live.show(nil) } } }
    var usesAutofocus = true
    /// How far the live view is turned on screen. All places in this class count in the turned picture. It changes together with
    /// the first picture that is drawn that way.
    @Published private(set) var turn = LiveTurn.none {
        didSet {
            guard turn != oldValue else { return }
            zoomCenter = turn.shown(oldValue.sent(zoomCenter))
            focus.move { turn.shown(oldValue.sent($0)) }
            arrange()
        }
    }
    /// Whether the window is arranged for a picture that is higher than wide.
    @Published private(set) var isUpright = false
    /// Whether the live view turns with the camera, and was not turned by hand since.
    @Published private(set) var followsCamera = true
    /// Works out how the live view has to be turned.
    private var rotation = AutoTurn() {
        didSet { if rotation.isFollowing != followsCamera { followsCamera = rotation.isFollowing } }
    }
    /// The camera that was measured last.
    private var turnedCamera: CameraID?
    /// What the last photos said about how the camera was held, for the timing report.
    private var photoTurns: [String] = []
    private var hasWarnedOfBattery = false

    var isConnected: Bool { cameraName != nil }
    /// Of the camera on screen, for examples.
    var rawEnding: String { shown?.driver.brand.raw ?? "CR3" }
    var isConnecting: Bool { session != nil && !isConnected }
    /// Told about each file that has arrived, and whether it completes its photo. A RAW and its JPEG come one after the other.
    var onPhoto: ((PhotoRecord, _ isWhole: Bool) -> Void)?
    /// Whether the connected model was never tried with this app.
    @Published private(set) var isUntried = false
    /// The camera, for the parts of the app that talk to it themselves.
    var remote: (any RemoteCamera)? { isConnected ? session : nil }

    init(purchases: Purchases? = nil) {
        self.purchases = purchases ?? .usual()
        let marks = MarkBook(), loader = PhotoLoader()
        self.marks = marks
        desk = PhotoDesk(marks: marks, loader: loader)
        library = LibraryModel(shoots: shoots, marks: marks, loader: loader)
        // What is noticed beside the live view need not be looked for again in the library.
        desk.onCheck = { [weak library] item, check in library?.learned(check, of: item) }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        focus.model = self
        client.model = self
        phone.model = self
        phone.page.onChange = { [weak self] in self?.stayAwake() }
        codes.model = self
        onSet.model = self
        voice.model = self
        copies.start(importer, shoots)
        series.onChange = { [weak self] in self?.stayAwake() }
        space.onLess = { [weak self] in self?.report(less: $0) }
        lookAtSpace()
        lightroom.start()
        connectPhotos()
        loadPhotos()
        library.lookQuietly()
        importer.onOpen = { [weak self] _ in self?.restLiveViewIfHidden() }
        importer.onHere = { [weak self] name, size in self?.isOnMacNow(name, size) }
        importer.onCopied = { [weak self] shoot in
            if shoot.folder == self?.shoots.current?.folder { self?.loadPhotos() }
        }
        importer.onSaved = { [weak self] file, shoot in self?.library.saved(file, into: shoot) }
        importer.onMarked = { [weak self] new, before, file in
            guard let marks = self?.marks else { return }
            let photo = ShootFiles.setFolder(of: file).appendingPathComponent(file.deletingPathExtension().lastPathComponent)
            // A mark that was given to the copy itself is not written over.
            if marks[photo] != new, marks[photo].isEmpty || marks[photo] == before { marks.set(new, for: photo) }
        }
        importer.onCull = { [weak self] in self?.library.cullLastImport() }
        finder.onStatus = { [weak self] id, text in MainActor.assumeIsolated { if self?.isOnScreen(id) == true { self?.status = text } } }
        finder.onConnect = { [weak self] id, driver in MainActor.assumeIsolated { self?.plugged(id, driver) } }
        finder.onDisconnect = { [weak self] id in
            // A cable that came out again before the camera had changed over from Wi-Fi.
            MainActor.assumeIsolated { if self?.wireless.isConnected(id) == false { self?.disconnected(id) } }
        }
        finder.onOpenFailed = { [weak self] id, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isOnScreen(id) { self.reconnect(id, after: error) } else { self.reopen(side: id, after: error) }
            }
        }
        joinWireless()
        importer.isLocked = { [purchases] isDemo in !purchases.isOpen && !(isDemo && !purchases.holdsDemo) }
        purchases.onOpen = { [weak self] in self?.letIn() }
        purchases.onBasic = { [weak self] in self?.goBasic() }
        purchases.isAtWork = { [weak self] in
            guard let self else { return false }
            return session != nil || !others.isEmpty || importer.phase == .copying || !toCopy.isEmpty
        }
        if purchases.isBasic { goBasic() }
        let arguments = Sandbox.arguments
        if arguments.contains("--demo") {
            let isWireless = arguments.contains("--demo-wifi")
            purchases.begin { [weak self] in if self?.purchases.holdsDemo == true { self?.startDemo(isWireless: isWireless) } }
            if !purchases.holdsDemo { startDemo(isWireless: isWireless) }
        } else if !Storage.isTryout {
            // A second copy that is only being tried out would take the camera from the one in use.
            purchases.begin { [weak self] in
                self?.finder.start()
                self?.wireless.start()
                self?.importer.watchCards()
            }
        }
        // A folder that stands in for a memory card, for trying the import without one.
        if let index = arguments.firstIndex(of: "--card"), arguments.indices.contains(index + 1) {
            importer.openFolder(URL(fileURLWithPath: arguments[index + 1], isDirectory: true), isDemo: true)
        }
    }

    /// With a camera that someone else moves and sets.
    func startDemo(with camera: SimulatedCamera) { startDemo(with: .demo(camera)) }
    func startDemo(with camera: SimulatedSony) { startDemo(with: .demo(camera)) }

    private func startDemo(with driver: CameraDriver) {
        demo = driver
        connect("Demo camera", driver)
    }

    /// The simulated Sony has only its drawing. It shows what differs on screen.
    private func startSonyDemo() {
        let isNew = Sandbox.arguments.contains("--demo-sony-new")
        let camera = SimulatedSony(isNew ? .lr1 : .a5100, photo: DemoPicture.jpeg(width: 3000, phase: 0), frame: DemoPicture.jpeg(width: 1024, phase: 0))
        startDemo(with: camera)
        Task.detached { [weak self] in
            var phase = 0.0
            while let self {
                phase += 0.02
                await camera.setFrame(DemoPicture.jpeg(width: 1024, phase: phase, look: DemoPicture.Look(showing: self.camera)))
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    /// With a camera on a simulated network. Nothing else is started, so that a test never reaches a real camera.
    func startDemo(with network: SimulatedWirelessCamera) {
        joinWireless()
        wireless.start(with: network)
    }

    private func joinWireless() {
        // Photos that were taken out of reach are found on the card.
        importer.onListed = { [weak self] files in self?.collectMissed(from: files) }
        wireless.onStatus = { [weak self] id, text in if self?.isOnScreen(id) == true, self?.isConnected == false { self?.status = text } }
        wireless.onConnect = { [weak self] id, driver in self?.found(id, driver) }
        wireless.onDisconnect = { [weak self] id in self?.disconnected(id) }
        wireless.onSilence = { [weak self] id, isSilent in if self?.shown?.name == id { self?.isSilent = isSilent } }
        wireless.end = { [weak self] id in await self?.disconnect(id) }
        wireless.isOnCable = { [weak self] id in
            guard let self else { return false }
            return changingOver.contains(id) || (session != nil && shown?.name == id && shown?.driver.isWireless == false) || others.contains { $0.id == id && !$0.driver.isWireless }
        }
    }

    /// - Parameter isWireless: it waits on a simulated network, where someone has to agree on the camera first.
    func startDemo(isWireless: Bool = false) {
        guard session == nil else { return }
        if Sandbox.arguments.contains(where: { $0.hasPrefix("--demo-sony") }) { return startSonyDemo() }
        let camera = SimulatedCamera(photo: DemoPicture.start(width: 2400), frame: DemoPicture.start(width: 1440))
        if isWireless, let network = try? SimulatedWirelessCamera(camera, answer: .ok(after: .seconds(6))) {
            startDemo(with: network)
            Self.act(network)
        } else {
            startDemo(with: camera)
        }
        Task.detached { [importer] in
            await camera.insertCard(DemoPicture.card())
            // About as long as a large photo takes over a fast cable, so an import can be watched and stopped.
            await camera.setReadDelay(.milliseconds(100))
            // Drawing the card takes longer than connecting, so it may have looked empty at first.
            await importer.read()
            var phase = 0.0, shown = -1, held = LiveTurn.none
            var scene = DemoPicture.scenes.isEmpty ? DemoPicture.practice.flatMap { CIImage(contentsOf: $0) } : nil
            var taken = DemoPicture.Look()
            let began = ContinuousClock.now
            while true {
                phase += 0.02
                let look = await DemoPicture.Look(of: camera, showing: self.camera)
                let shots = await camera.exposures.count, scenes = DemoPicture.scenes
                let turn = DemoPicture.held(after: ContinuousClock.now - began)
                let file = scenes.isEmpty ? nil : scenes[shots % scenes.count], isNew = file != nil && shots != shown
                if let file, isNew { scene = CIImage(contentsOf: file, options: [.applyOrientationProperty: true]) }
                // The practice photo comes out in the light that the dials are set to.
                var light = look
                (light.zoom, light.corner) = (1, .zero)
                let isRelit = scenes.isEmpty && scene != nil && light != taken
                if isRelit || (scenes.isEmpty && scene != nil && turn != held) {
                    if turn != held { await camera.hold(roll: [.right: -90, .left: 90][turn] ?? 0) }
                    (taken, held) = (light, turn)
                    if let scene { await camera.setPhoto(turn.noted(in: DemoPicture.view(of: DemoPicture.lying(scene, turn), width: 2400, look: light))) }
                } else if isNew || turn != held {
                    (shown, held) = (shots, turn)
                    await camera.hold(roll: [.right: -90, .left: 90][turn] ?? 0)
                    if turn == .none, let photo = file.flatMap({ try? Data(contentsOf: $0) }) {
                        await camera.setPhoto(photo)
                    } else {
                        // Like a camera's, it lies on its side and says so.
                        let photo = scene.map { DemoPicture.view(of: DemoPicture.lying($0, turn), width: 3000, look: DemoPicture.Look()) }
                            ?? DemoPicture.jpeg(width: 3000, phase: 0, turn: turn)
                        await camera.setPhoto(turn.noted(in: photo))
                    }
                }
                await camera.setFrame(scene.map { DemoPicture.view(of: DemoPicture.lying($0, turn), width: 1440, look: look) }
                    ?? DemoPicture.jpeg(width: 960, phase: phase, look: look, turn: turn))
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        // A second camera, with a drawing of its own.
        if Sandbox.arguments.contains("--demo-two") {
            let second = SimulatedCamera(photo: DemoPicture.jpeg(width: 3000, phase: 2), frame: DemoPicture.jpeg(width: 960, phase: 2))
            found("Second demo camera", .demo(second))
        }
        // To check by eye what a camera that runs out of power looks like.
        if Sandbox.arguments.contains("--demo-battery") {
            Task.detached {
                for level: UInt32 in [5, 0] { // about a quarter, then almost empty
                    try? await Task.sleep(for: .seconds(15))
                    await camera.change(.battery, to: level)
                }
            }
        }
        // To check by eye that the app comes back from a loose cable.
        guard !isWireless, Sandbox.arguments.contains("--demo-faults") else { return }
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

    /// The simulated camera is about as fast as over good Wi-Fi. With `--demo-faults` someone carries it out of reach now and then.
    private static func act(_ network: SimulatedWirelessCamera) {
        network.setRadio(.init(bytesPerSecond: 12_000_000, delay: .milliseconds(5)))
        guard Sandbox.arguments.contains("--demo-faults") else { return }
        Task.detached { [weak network] in
            var round = 0
            while true {
                try? await Task.sleep(for: .seconds(25))
                guard let network else { return }
                network.setAway(true)
                try? await Task.sleep(for: .seconds(22))
                round += 1
                await network.camera.shootUnplugged(name: String(format: "ALONE%03d.JPG", round), taken: CameraClock.now)
                network.setAway(false)
            }
        }
    }

    // MARK: The trial

    private func mayConnect(_ driver: CameraDriver) -> Bool {
        purchases.look()
        return purchases.isOpen || purchases.isBasic || (driver.isDemo && !purchases.holdsDemo)
    }

    /// Leaves the camera to itself and to other apps, until it may be connected.
    private func hold(_ name: CameraID, _ driver: CameraDriver) {
        if driver.isWireless { wireless.rest(name) } else { finder.release(name) }
        (shown, lastFrame, reconnects) = (nil, nil, 0)
        heldCamera = name
        status = loc("\(name) is there, and waits for the free trial of Clickstop.")
    }

    private func letIn() {
        series.planAsBefore()
        loadPhotos()
        importer.read()
        // From the free version, in the middle of a shoot: from now on, photos are saved here.
        if let session, let name = cameraName, let shown, session.showsCard { importer.connect(session, camera: name, isDemo: shown.driver.isDemo) }
        letInHeld()
    }

    /// Ends what the free version does not have. No camera is connected now, and what was set up for it comes back with Premium.
    private func goBasic() {
        voice.stop()
        client.page.stop()
        client.hide()
        phone.page.stop()
        stopLiveRecording()
        (codes.isOn, firesAll, shoots.isChoosing, isChoosingSet, importer.isOpen) = (false, false, false, false, false)
        (series.isOpen, client.isOpen, onSet.isOpen) = (false, false, false)
        series.planOnce(SeriesPlan())
        // Photos from the trial are in the library. None would ever follow them here.
        desk.close()
        desk.fill([])
        // The trial had been used before.
        letInHeld()
    }

    private func letInHeld() {
        guard heldCamera != nil else { return }
        heldCamera = nil
        if let demo { connect("Demo camera", demo) } else { lookAgain() }
    }

    /// - Parameter open: the session, if the camera was already connected beside another one.
    private func connect(_ name: String, _ driver: CameraDriver, open: (any RemoteCamera)? = nil) {
        guard session == nil else { return }
        // One that is only changing its place on screen was let in before.
        guard open != nil || mayConnect(driver) else { return hold(name, driver) }
        heldCamera = nil
        if turnedCamera != name { rotation.forget() }
        turnedCamera = name
        // The camera may still have settings that were changed over the lost connection.
        let session = open ?? driver.connect(lostSessions[name])
        self.session = session
        shown = (name, driver)
        isWireless = driver.isWireless
        isSilent = false
        connectedAt = .now
        status = loc("Starting \(name)…")
        problem = nil
        let began = ContinuousClock.now
        work.append(Task {
            do {
                if open == nil { try await session.open() }
                timings.add(.connect, since: began)
                // Nothing is copied then, so a camera that sends its photos only to the Mac has to change that.
                if purchases.isBasic {
                    do { try await session.keepOnCard() } catch where !CameraError.isLinkLost(error) { log.add(.problem, "New photos could not be sent to the card. \(error.localizedDescription)") }
                }
                let first = (await session.status, await session.notes)
                // It was disconnected while it was still starting. By now it has the photos that the lost session kept.
                guard isWanted(session) else {
                    lostSessions[name] = session
                    return
                }
                lostSessions[name] = nil
                (camera, notes) = first
                cameraName = name
                link = driver.isDemo || driver.isWireless ? nil : USBLink.camera(from: driver.brand)
                status = loc("Connected")
                log.add(.event, "\(name): \(link.map { $0.name + ($0.isBehindHub ? " through a hub" : "") } ?? linkName ?? "no USB speed known")"
                    + (camera.battery.map { ", battery about \($0)%" } ?? "") + (camera.photosLeft.map { ", room for \($0) photos on the card" } ?? ""))
                isUntried = !driver.isDemo && !driver.brand.tried.contains(name)
                if isUntried { tellUntried(name) }
                tellWherePhotosAre(name)
                space.warnAgain()
                lookAtSpace()
                lastFrame = nil
                do {
                    if !isLiveViewResting { try await session.startLiveView() }
                } catch where !CameraError.isLinkLost(error) && !(error is CancellationError) {
                    problem = loc("Live view did not start. \(error.localizedDescription)")
                }
                guard isWanted(session) else { return }
                watch(session, since: began)
                copyWaiting(from: session)
                if purchases.isBasic {
                    // What was taken without the cable stays on the card too.
                    lostAt = nil
                } else if session.showsCard { importer.connect(session, camera: name, isDemo: driver.isDemo) } else { importer.cardlessCamera = name }
            } catch {
                await recover(session, from: error)
            }
        })
    }

    /// For a task that works with the camera: whether it was neither stopped nor followed by another connection.
    private func isWanted(_ session: any RemoteCamera) -> Bool { !Task.isCancelled && self.session === session }

    // MARK: Several cameras

    /// Whether this camera is the one on screen, or will be.
    private func isOnScreen(_ id: CameraID) -> Bool { shown?.name == id || (session == nil && shown == nil) }

    /// The first camera comes on screen, and others beside it.
    func found(_ id: CameraID, _ driver: CameraDriver) {
        // While the camera on screen is away, another one takes its place, as after a change of the body.
        guard session != nil, shown?.name != id else { return connect(id, driver) }
        guard mayConnect(driver), !purchases.isBasic else { return driver.isWireless ? wireless.rest(id) : finder.release(id) }
        add(SideCamera(id: id, name: id, driver: driver, session: driver.connect(lostSessions[id]), isOpen: false))
        log.add(.event, "\(id) is connected beside \(shown?.name ?? "another camera")")
    }

    private func add(_ side: SideCamera) {
        side.place = { [weak self] object, side in
            self?.shoots.place(for: object.fileName, camera: side.name) ?? Place(folder: Storage.photos, fileName: object.fileName, shoot: nil)
        }
        side.onPhoto = { [weak self] side, photo in try await self?.copy(photo, from: side) }
        side.onReady = { [weak self] side in
            self?.sideFaults[side.id] = nil
            self?.lostSessions[side.name] = nil
            self?.bringBack(to: side)
        }
        side.copiesOnlyJPEG = { [weak self] in self?.copiesOnlyJPEG ?? false }
        side.onMovie = { [weak self] side, movie in self?.copy(movie: movie, from: side.session, of: side.name) }
        side.onStay = { [weak self] raw, side in
            Task { try? await side.session.confirmStored(raw) }
            self?.importer.staysOnCard(raw)
            self?.log.add(.event, "\(raw.fileName) stays on the memory card, because its JPEG is saved")
        }
        side.onLost = { [weak self] side, error in
            guard let self else { return }
            others.removeAll { $0 === side }
            if side.camera.photosLeft != nil { problem = loc("\(side.name) is not connected any more. Photos that were not copied are on its card. \(error.localizedDescription)") }
            lose(side)
            if side.driver.isDemo { return }
            reopen(side: side.id, after: error)
        }
        others.append(side)
        side.start()
    }

    private func lose(_ side: SideCamera) {
        if side.isReady { lostSessions[side.name] = side.session }
        Task { keep(await side.pause(isLost: true), of: side) }
    }

    /// Photos of a camera that is away wait until it is back, on screen or beside it.
    private func keep(_ photos: [SideCamera.Waiting], of side: SideCamera) {
        guard !photos.isEmpty else { return }
        toCopy += photos.map { WaitingPhoto(object: $0.object, place: $0.place, camera: side.name, isFromLostConnection: true) }
        // It can be back already.
        if let again = others.first(where: { $0.name == side.name && $0.isReady }) { bringBack(to: again) }
        if let session, isConnected { copyWaiting(from: session) }
        if lostSessions[side.name] != nil { copyWithoutCamera(from: side.session, of: side.name) }
    }

    private func bringBack(to side: SideCamera) {
        let photos = toCopy.filter { $0.camera == side.name }
        guard !photos.isEmpty else { return }
        toCopy.removeAll { $0.camera == side.name }
        side.take(photos.map { ($0.object, $0.place) })
    }

    private func reopen(side id: CameraID, after error: any Error) {
        let faults = sideFaults[id, default: 0] + 1
        sideFaults[id] = faults
        let wait = min(pow(2, Double(faults - 1)), 8)
        if faults > 6 && !CameraError.isLinkLost(error) || !wireless.reopen(id, after: wait), faults > 6 || !finder.reopen(id, after: wait) {
            log.add(.problem, "\(id) could not be connected again. \(error.localizedDescription)")
        }
    }

    private func copy(_ waiting: SideCamera.Waiting, from side: SideCamera) async throws {
        let object = waiting.object, place = waiting.place
        for attempt in 1... {
            do {
                if waiting.isReturning, try await !side.session.stillHas(object) { throw UnknownPhoto() }
                let url = try await PhotoStore.save(object, from: side.session, in: place.folder) { [shoots, name = side.name] in await shoots.fileName(for: place, at: $0, camera: name) }
                describe(url, in: place.shoot)
                try? await side.session.confirmStored(object)
                await finish(object, savedAs: url, in: place, from: side.name)
                return
            } catch {
                // It waits for the camera to come back.
                if CameraError.isLinkLost(error) { throw error }
                if error is UnknownPhoto || attempt == 3 || Self.isFull(error) {
                    tellNotCopied(WaitingPhoto(object: object, place: place, camera: side.name), of: side.name, isHere: await side.session.isHere(object),
                                  because: error.localizedDescription)
                    throw error
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    /// Everything that follows once a photo is safely on the Mac.
    private func finish(_ object: CameraObject, savedAs url: URL, in place: Place, from camera: String?) async {
        log.add(.photo, "\(object.fileName) of \(camera ?? "the camera") is saved as \(url.lastPathComponent)")
        space.saved(url, size: object.size)
        importer.remember(object, copy: url)
        send(url, to: place.shoot)
        copies.add(url, of: place.shoot)
        // Now, because more photos can arrive while this one waits to be shown.
        let pair = WaitingPhoto(object: object, place: place, camera: camera).pair
        let isWhole = !toCopy.contains { $0.pair == pair }
        // Read and drawn while the next photo is on its way, and still one after the other.
        let previous = shower
        toShow += 1
        shower = Task {
            await previous?.value
            await show(url, in: place, from: camera, isWhole: isWhole)
            toShow -= 1
        }
    }

    var canSwitchCamera: Bool {
        // An import from this camera would be cut off.
        !(importer.isCopying && importer.source?.kind == .camera) && !isSwitchingCamera && !series.isRunning && !isShooting && !camera.isRecording && !isSwitchingMovie && (session == nil || isConnected)
    }

    /// Goes round the cameras that are ready.
    func showNextCamera() {
        if let next = others.first(where: \.isReady) { use(next) }
    }

    /// Brings another camera on screen. The one that was there goes on beside it.
    func use(_ side: SideCamera) {
        guard canSwitchCamera, side.isReady, !isQuitting else { return }
        isSwitchingCamera = true
        Task {
            defer { isSwitchingCamera = false }
            keep(await side.pause(), of: side)
            // The loops end first, so that no photo comes in between. The photos that they found are copied.
            let loops = work
            loops.forEach { $0.cancel() }
            for loop in loops { await loop.value }
            // Without a connection, a RAW and its JPEG wait for the camera together.
            while isCopying || (session != nil && !rawHold.isEmpty) { try? await Task.sleep(for: .milliseconds(50)) }
            guard others.contains(where: { $0 === side }) else {
                // It was unplugged meanwhile, so the camera on screen stays.
                if let session { watch(session, since: .now) }
                return
            }
            others.removeAll { $0 === side }
            if let session, let shown {
                let coming = coming
                reset(loc("Changing to \(side.name)…"))
                lastFrame = nil
                self.shown = nil
                await session.stopLiveView()
                add(SideCamera(id: shown.name, name: shown.name, driver: shown.driver, session: session, isOpen: true, coming: coming))
            }
            coming = side.coming
            // The names of the other camera's photos say nothing about this one's.
            shotNames = RecentNames()
            connect(side.name, side.driver, open: side.session)
            while !isConnected, session != nil { try? await Task.sleep(for: .milliseconds(20)) }
        }
    }

    // MARK: Turning the live view

    /// Takes over what was chosen for the live view.
    func rotate(by choices: ScreenChoices) {
        var new = rotation
        (new.isOn, new.chosen) = (choices.rotatesWithCamera, choices.turn)
        rotation = new
        turnNow()
    }

    /// Lets the camera have its say again.
    func followCamera() {
        rotation.follow()
        turnNow()
    }

    /// - Returns: what to keep for the next time. Nil if it is only for as long as the camera is held like this.
    func turnLiveView(by degrees: Int) -> LiveTurn? {
        let new = rotation.turn.turned(by: degrees)
        defer { turnNow() }
        return rotation.turnByHand(to: new) ? new : nil
    }

    /// While pictures come, the next one brings the turn with it.
    private func turnNow() {
        if !hasFrame || isLiveViewResting, turn != rotation.turn { turn = rotation.turn }
    }

    /// Makes room for the picture as it is turned. Not while a photo is open: the filmstrip would jump between two photos.
    func arrange() {
        if desk.current == nil, isUpright != turn.isSideways { isUpright = turn.isSideways }
    }

    // MARK: Loops

    private func watch(_ session: any RemoteCamera, since began: ContinuousClock.Instant) {
        work.append(Task { await self.watchLiveView(session, since: began) })
        work.append(Task { await self.watchEvents(session) })
    }

    private func watchLiveView(_ session: any RemoteCamera, since began: ContinuousClock.Instant) async {
        var previous: ContinuousClock.Instant?
        /// Came while the one before was drawn.
        var ahead: LiveFrame?
        var faults = 0
        while !Task.isCancelled {
            do {
                if isLiveViewResting {
                    (previous, ahead) = (nil, nil)
                    try await Task.sleep(for: .milliseconds(100))
                    continue
                }
                var next = ahead
                ahead = nil
                if next == nil { next = try await session.liveFrame() }
                guard let news = next else {
                    try await Task.sleep(for: .milliseconds(5))
                    continue
                }
                faults = 0
                if liveViewFault != nil { liveViewFault = nil }
                // The camera sends the next one while this one is measured and drawn. Photos on their way to the Mac go first.
                let asks = !isCopying
                async let coming = asks ? session.liveFrame() : nil
                let probe = live.probe
                if let level = news.level { rotation.measured(roll: level.roll, pitch: level.pitch, at: ProcessInfo.processInfo.systemUptime) }
                let turn = rotation.turn
                guard let shown = await Self.draw(news.jpeg, turn, with: tools, zone: scopes?.choices.markedLevels, probe: probe, wish: scopeWish) else {
                    ahead = try await coming
                    continue
                }
                live.show(scopes == nil ? nil : shown.reading)
                live.patch = shown.patch
                live.count += 1
                if turn != self.turn { self.turn = turn }
                live.focus = turn == .none ? news.focus : news.focus.map { FocusFrame(area: turn.shown($0.area), state: $0.state) }
                live.jpeg = news.jpeg
                recorder.add(news.jpeg)
                frame = shown.image
                if let previous { timings.add(.frameGap, since: previous) } else { timings.add(.firstFrame, since: began) }
                previous = .now
                ahead = try await coming
            } catch {
                if CameraError.isLinkLost(error) { return await recover(session, from: error) }
                // A camera that shows a menu or records a movie can refuse for a while.
                faults += 1
                previous = nil
                // Without a picture there is room to say it at once. A picture that stops for a moment can stay.
                if faults >= (hasFrame ? 10 : 3) {
                    if hasFrame { problem = loc("Live view stopped. It returns by itself once the camera allows it. \(error.localizedDescription)") }
                    frame = nil
                    if liveViewFault != error.localizedDescription { liveViewFault = error.localizedDescription }
                }
                try? await Task.sleep(for: .milliseconds(faults < 10 ? 200 : 1000))
            }
        }
    }

    /// Areas and points are places in the whole picture. While it is magnified, all that is on screen is measured.
    private var scopeWish: ScopeWish? {
        guard var choices = scopes?.choices else { return nil }
        if isZoomed {
            choices.removePoints()
            return ScopeWish(choices)
        }
        let size = live.frame.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 3, height: 2)
        return ScopeWish(choices, area: choices.area.part(of: size, crop: scopes?.crop, focus: live.focusAreas))
    }

    /// The cable carries either live view or photos, so importing goes faster without it. Behind the library it would only
    /// warm the camera up. New photos still come in.
    private func restLiveViewIfHidden() {
        let rests = importer.isOpen || library.isOpen
        guard rests != isLiveViewResting else { return }
        isLiveViewResting = rests
        guard let session, isConnected else { return }
        if rests, isZoomed { isZoomed = false }
        let previous = liveViewSwitch
        liveViewSwitch = Task {
            await previous?.value
            do {
                if rests { await session.stopLiveView() } else { try await session.startLiveView() }
            } catch {
                problem = loc("Live view did not start again. \(error.localizedDescription)")
            }
        }
    }

    private func watchEvents(_ session: any RemoteCamera) async {
        let name = cameraName
        var lastKeepAwake = ContinuousClock.now
        var faults = 0
        while !Task.isCancelled {
            do {
                try await session.pollEvents()
                let latest = await session.status
                // The live view can have noticed a lost connection meanwhile. The photos count in any case.
                if self.session === session, latest != camera {
                    let before = camera
                    camera = latest
                    if ([.mode, .exposureCompensation] + CameraStatus.exposure).contains(where: { latest.values[$0] != before.values[$0] }) { measureLight() }
                }
                enqueue(await session.takePendingObjects(), from: session, of: name)
                if await session.isShuttingDown { return await forget(session, loc("The camera turned itself off.")) }
                if ContinuousClock.now - lastKeepAwake > .seconds(10) {
                    lastKeepAwake = .now
                    lookAtSpace()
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
    private func enqueue(_ objects: [CameraObject], from session: any RemoteCamera, of name: String?) {
        for object in objects { log.add(.photo, "The camera announced \(object.fileName), \(object.size / 1_000_000) MB") }
        let wanted = purchases.isBasic ? leave(objects, of: session) : objects
        for movie in wanted where movie.isMovie { copy(movie: movie, from: session, of: name) }
        let objects = wanted.filter { !$0.isMovie }
        guard !objects.isEmpty else { return }
        for object in objects { coming.arrived(object.fileName) }
        if !series.isRunning { awake.used() }
        // Numbers follow the order the photos were taken in, not the order they are copied in.
        let places = objects.map { ($0, shoots.place(for: $0.fileName, camera: name, group: seriesFolders?.folder(for: $0.fileName))) }
        for (object, place) in places.sorted(by: { $0.0.size < $1.0.size }) {
            queue(WaitingPhoto(object: object, place: place, camera: name, isFromLostConnection: self.session !== session))
        }
        copyWaiting(from: self.session ?? session)
    }

    /// In the free version, photos stay on the camera's card. A new one is only shown for a moment.
    /// - Returns: what is on no card. That is saved like any photo, because it would be lost.
    private func leave(_ objects: [CameraObject], of session: any RemoteCamera) -> [CameraObject] {
        let left = objects.filter { !$0.isHeldForHost }
        for object in left {
            // Whoever buys it now gets the next photos, and imports these.
            shotNames.insert(object.fileName)
            if !object.isMovie { coming.arrived(object.fileName) }
            log.add(.event, "\(object.fileName) stays on the memory card")
        }
        if !left.isEmpty {
            shutterTimes.removeAll()
            awake.used()
        }
        if let photo = left.filter({ !$0.isMovie }).min(by: { $0.size < $1.size }) { peek(at: photo, of: session) }
        return objects.filter(\.isHeldForHost)
    }

    /// Shows a photo that stays on the card. Of a pair, the JPEG is enough.
    private func peek(at photo: CameraObject, of session: any RemoteCamera) {
        let name = (photo.fileName as NSString).deletingPathExtension
        if let peeked, peeked.name == name, peeked.size <= photo.size { return }
        // A RAW takes long over Wi-Fi, and by then the next photo is due.
        guard showsNewPhotos, camera.isSingle, !isHolding, !isWireless || photo.size < 12_000_000 else { return }
        peeked = (name, photo.size)
        peeker?.cancel()
        peeker = Task {
            // The JPEG can be announced right after the RAW.
            try? await Task.sleep(for: .milliseconds(150))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("New photo \(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            do {
                let file = try await PhotoStore.save(photo, from: session, in: folder, as: photo.fileName, turn: { try Task.checkCancellation() })
                guard let picture = await Self.picture(of: file), !Task.isCancelled, self.session === session else { return }
                glance(at: picture)
            } catch where !(error is CancellationError) {
                log.add(.event, "\(photo.fileName) could not be shown. \(error.localizedDescription)")
            } catch {}
        }
    }

    /// Movies are large, so they wait whenever a photo has to be copied. They stay on the card in any case.
    private func copy(movie: CameraObject, from session: any RemoteCamera, of camera: String?) {
        guard copiesMovies else {
            log.add(.event, "\(movie.fileName) stays on the memory card of \(camera ?? "the camera")")
            return
        }
        let place = shoots.place(for: movie.fileName, camera: camera)
        let taken = CameraClock.now
        let previous = movieCopier
        moviesToCopy += 1
        movieCopier = Task { [self] in
            await previous?.value
            defer { (moviePart, moviesToCopy) = (nil, moviesToCopy - 1) }
            do {
                try await waitForPhotos(session)
                moviePart = (movie.fileName, 0)
                // A movie past 4 GB has more bytes than the camera can say here, and half a movie must not pass for a whole one.
                guard movie.size < Int(UInt32.max), try await session.stillHas(movie) else { throw CameraError.tooLarge }
                let count = Count()
                let url = try await PhotoStore.save(movie, from: session, in: place.folder, turn: { [weak self] in
                    try await self?.movieTurn(count.next(), of: movie, over: session)
                }, namer: { [shoots] in await shoots.fileName(for: place, at: $0, taken: taken, camera: camera) })
                log.add(.photo, "\(movie.fileName) is saved as \(url.lastPathComponent)")
                importer.remember(movie, copy: url)
                copies.add(url, of: place.shoot)
                space.saved(url, size: movie.size)
                if ["MP4", "MOV"].contains(url.pathExtension.uppercased()) { send(url, to: place.shoot) }
            } catch {
                notCopied.append(NotCopied(name: movie.fileName, size: movie.size))
                problem = loc("\(movie.fileName) was not copied. It is still on the memory card, and Import from Camera or a card reader brings it over. \(error.localizedDescription)")
            }
        }
    }

    /// Lets waiting photos go first.
    private func movieTurn(_ part: Int, of movie: CameraObject, over session: any RemoteCamera) async throws {
        try await waitForPhotos(session)
        // Each part is a megabyte. The screen needs to know only of whole percents.
        let percent = min(100, part * 104_857_600 / max(movie.size, 1))
        if moviePart?.percent != percent { moviePart = (movie.fileName, percent) }
    }

    /// Waits until no camera has a photo to copy.
    private func waitForPhotos(_ session: any RemoteCamera) async throws {
        // While another camera comes on screen, neither of the two is anywhere for a moment.
        while isSwitchingCamera || (isInUse(session) && (isCopying || others.contains { !$0.waiting.isEmpty })) {
            try await Task.sleep(for: .milliseconds(50))
        }
        guard isInUse(session) else { throw CameraError.disconnected }
    }

    /// Whether the connection is that of the camera on screen or of one beside it.
    private func isInUse(_ session: any RemoteCamera) -> Bool {
        self.session === session || others.contains { $0.session === session }
    }

    private func hasOwn(_ photos: [WaitingPhoto]) -> Bool { photos.contains { $0.camera == cameraName } }

    /// Photos taken with the camera's own button while the cable was out follow in the order they were taken.
    private func collectMissed(from card: [CardFile]) {
        guard let since = lostAt, let session, lostCamera == cameraName else { return }
        lostAt = nil
        // Another camera can have photos of the same names.
        let waiting = Set((toCopy + rawHold.items).filter { $0.camera == cameraName }.map(\.object.fileName))
        let missed = MissedPhotos.find(on: card, shot: shotNames.names, lostAt: since) { waiting.contains($0.name) || importer.isKnown($0) }
        guard !missed.isEmpty else { return }
        // After a long break they may belong to another shoot, and that is for the photographer to say.
        guard CameraClock.now.timeIntervalSince(since) < 1800, missed.count <= 200 else {
            problem = loc("\(missed.count) photos were taken without the cable. Choose Import from Camera to sort them.")
            return
        }
        for file in missed {
            queue(WaitingPhoto(object: file.object, place: shoots.place(for: file.name, camera: cameraName), camera: cameraName, isCollected: true))
        }
        copyWaiting(from: session)
    }

    /// Everything is copied, except perhaps a RAW whose JPEG is on its way.
    private func queue(_ photo: WaitingPhoto) {
        // A file that is only in the camera's memory would be lost.
        guard copiesOnlyJPEG, RawHold<WaitingPhoto>.isRaw(photo.object.fileName), !photo.object.isHeldForHost else { return toCopy.append(photo) }
        if rawHold.hold(photo, of: photo.pair) { return leaveOnCard(photo) }
        Task {
            // The camera announces both files at once, or shortly after each other.
            try? await Task.sleep(for: .seconds(5))
            while toCopy.contains(where: { $0.pair == photo.pair }) { try? await Task.sleep(for: .seconds(1)) }
            if let alone = rawHold.release(photo.pair) { copyHeld([alone]) }
        }
    }

    private func leaveOnCard(_ raw: WaitingPhoto) {
        // Otherwise it would be fetched as a missed photo after the cable was out.
        shotNames.insert(raw.object.fileName)
        // A camera that sent it all the same can forget it.
        if let session { Task { try? await session.confirmStored(raw.object) } }
        importer.staysOnCard(raw.object)
        log.add(.event, "\(raw.object.fileName) stays on the memory card, because its JPEG is saved")
    }

    private func copyHeld(_ raws: [WaitingPhoto]) {
        guard !raws.isEmpty else { return }
        toCopy += raws.map { raw in
            var raw = raw
            raw.isFromLostConnection = losses > 0
            return raw
        }
        if let session { copyWaiting(from: session) }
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

    /// Stores the photos that a lost connection had brought over already. They need no camera any more, and may be nowhere else.
    private func copyWithoutCamera(from session: any RemoteCamera, of camera: String) {
        let previous = copier
        copier = Task {
            await previous?.value
            for photo in toCopy where photo.camera == camera {
                guard await session.isHere(photo.object) else { continue }
                _ = await copy(photo, from: session)
            }
            if self.session == nil, status.hasPrefix(awayMessage) { status = awayMessage + waitingNote }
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
                    // The next connection may have taken it over meanwhile.
                    guard self.session === session else { return false }
                    return giveUp(waiting, isHere: false, because: loc("The camera did not recognize it after reconnecting."))
                }
                let url = try await PhotoStore.save(object, from: session, in: place.folder) { [shoots] in await shoots.fileName(for: place, at: $0, camera: waiting.camera) }
                describe(url, in: place.shoot)
                toCopy.removeAll { $0.id == waiting.id }
                let seconds = (ContinuousClock.now - began) / .seconds(1)
                if let shutter { timings.add(.photoSaved, since: shutter) }
                // A small file takes as long as the questions around it, and says little about the speed.
                if object.size > 1_000_000 { timings.add(.downloadRate, Double(object.size) / 1_000_000 / seconds) }
                // The photo is safe by now, whatever the camera answers.
                try? await session.confirmStored(object)
                shotNames.insert(object.fileName)
                if copiesOnlyJPEG, !RawHold<WaitingPhoto>.isRaw(object.fileName), let raw = rawHold.jpegIsSafe(waiting.pair) { leaveOnCard(raw) }
                await finish(object, savedAs: url, in: place, from: waiting.camera)
                return true
            } catch {
                let isHere = await session.isHere(object)
                guard self.session === session || isHere else { return false }
                if CameraError.isLinkLost(error) {
                    await recover(session, from: error)
                    return false
                }
                if attempt == 3 || Self.isFull(error) { return giveUp(waiting, isHere: isHere, because: error.localizedDescription) }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        return true
    }

    /// A full drive is as full a moment later, and reading the photo again would only keep the camera busy.
    private static func isFull(_ error: any Error) -> Bool { (error as? CocoaError)?.code == .fileWriteOutOfSpace }

    private func giveUp(_ waiting: WaitingPhoto, isHere: Bool, because reason: String) -> Bool {
        toCopy.removeAll { $0.id == waiting.id }
        if !RawHold<WaitingPhoto>.isRaw(waiting.object.fileName), let raw = rawHold.release(waiting.pair) { copyHeld([raw]) }
        tellNotCopied(waiting, of: nil, isHere: isHere, because: reason)
        return true
    }

    /// The message goes with the next photo. What is only on the card must not be forgotten with it: cards are formatted.
    private func tellNotCopied(_ photo: WaitingPhoto, of camera: String?, isHere: Bool, because reason: String) {
        let object = photo.object, isOnlyHere = isHere && object.isHeldForHost
        let place = isOnlyHere ? loc("It is only in Clickstop's memory, so save it before you quit.") : object.isHeldForHost ? loc("It was only in the camera's memory.")
            : loc("It is still on the memory card.")
        let name = camera.map { loc("\(object.fileName) of \($0)") } ?? object.fileName
        problem = isOnlyHere ? loc("\(name) was not saved. \(place) \(reason)") : loc("\(name) was not copied. \(place) \(reason)")
        guard isHere || !object.isHeldForHost else { return }
        notCopied.append(NotCopied(name: object.fileName, size: object.size, photo: photo, isOnlyHere: isOnlyHere))
        isAboutCopy = true
    }

    /// An import brought a file over.
    func isOnMacNow(_ name: String, _ size: Int) {
        // The camera cannot say how large a file is from 4 GB on.
        guard let index = notCopied.firstIndex(where: { $0.name == name && ($0.size == size || $0.size >= Int(UInt32.max)) }) else { return }
        notCopied.remove(at: index)
    }

    /// What is on a card can be found again there. What is only here stays, or it would be lost.
    func dismissNotCopied() { notCopied.removeAll { !$0.isOnlyHere } }

    /// Whether a camera is connected that still has one of them.
    var canCopyAgain: Bool {
        notCopied.contains { file in
            guard let photo = file.photo else { return false }
            if file.isOnlyHere { return true }
            return isConnected && photo.camera == cameraName || others.contains { $0.isReady && $0.name == photo.camera }
        }
    }

    /// Straight from the camera and into the shoot they were taken for. What fails again comes back here.
    func copyAgain() {
        problem = nil
        let photos = notCopied.compactMap(\.photo)
        notCopied.removeAll { $0.photo != nil }
        toCopy += photos.map { photo in
            var photo = photo
            photo.isFromLostConnection = true
            return photo
        }
        for side in others where side.isReady { bringBack(to: side) }
        if let session, isConnected { copyWaiting(from: session) }
        for (name, session) in lostSessions { copyWithoutCamera(from: session, of: name) }
    }

    private func describe(_ url: URL, in shoot: Shoot?) {
        // Without a shoot, a photo still gets the photographer and copyright.
        let described = shoot ?? shoots.credited(Shoot(name: "", root: shoots.root))
        guard let notes = described.notes else { return }
        do {
            if let sidecar = try notes.write(beside: url, in: described) { copies.add(sidecar, of: shoot) }
        } catch {
            problem = loc("\(url.lastPathComponent) is saved, but its copyright and caption are not. \(error.localizedDescription)")
        }
    }

    private func send(_ url: URL, to shoot: Shoot?) {
        guard let shoot, shoot.sendsToLightroom else { return }
        do {
            try lightroom.send(url, to: shoot)
        } catch {
            problem = loc("\(url.lastPathComponent) is saved, but was not sent to Lightroom. \(error.localizedDescription)")
        }
    }

    /// When the last photo came. Heavy work waits a while after it.
    private var lastArrival = ContinuousClock.now - .seconds(60)

    /// What the last photo was taken with, for the report. It shows whether the dials were right.
    private var lastExposure = "none"

    private func show(_ url: URL, in place: Place, from camera: String?, isWhole: Bool) async {
        lastArrival = .now
        // A RAW and its JPEG can be in different folders, but belong to one set.
        let id = ShootFiles.setFolder(of: url).appendingPathComponent(url.deletingPathExtension().lastPathComponent)
        let known = desk.items.first { $0.id == id }?.record
        let record = await Self.record(of: url, id: id, beside: known)
        if known == nil { desk.welcome(record) }
        desk.add(CullItem(record), at: 0)
        library.arrived(record)
        onPhoto?(record, isWhole)
        if known == nil, camera == cameraName, let facts = record.facts {
            shotISO = facts.iso
            lastExposure = loc("\(facts.shutter.map { "\($0)" } ?? "?") s, f/\(facts.aperture.map { "\($0)" } ?? "?"), ISO \(facts.iso.map(String.init) ?? "?")")
            rotation.photo(orientation: facts.orientation)
            photoTurns = photoTurns.suffix(7) + ["\(facts.orientation) at \(turn.rawValue)"]
            turnNow()
        }
        // Between the photos of a focus stack the picture changes on purpose, and other cameras see the set from elsewhere.
        if known == nil, camera == cameraName, !(series.isRunning && series.plan.shot == .stack) { onSet.arrived(CullItem(record)) }
        // The second half of a pair may arrive after the photo was marked.
        if !marks[id].isEmpty { sendMarks(of: [id]) }
        if !marks.adjustment(of: id).isEmpty { sendLooks(of: [id]) }
        if camera == cameraName, let data = await Self.read(url), let total = session?.shotsTaken(inPhoto: data) { photoTotal = total }
        // The RAW of a pair comes second and shows the same picture.
        guard known == nil, let large = await Self.picture(of: url) else { return }
        lastPhotoImage = large
        // A photo that arrives with a look is seen with it.
        let look = marks.adjustment(of: id)
        guard !look.isEmpty, let plain = Picture(large) else { return glance(at: large) }
        glance(at: await Task.detached { plain.adjusted(look, light: RawPhoto.light(of: url)).image }.value ?? large)
    }

    // MARK: The photo that was just taken

    /// Whether a new photo is large for a moment. The screen says so.
    var showsNewPhotos = false
    /// It covers the live view, which goes on below it.
    @Published private(set) var glance: CGImage?
    private var glanceEnd: Task<Void, Never>?
    private static let glanceTime = Duration.seconds(2)

    /// The photo on the card that is fetched for it, and the last one that was.
    private var peeker: Task<Void, Never>?
    private var peeked: (name: String, size: Int)?

    /// Not where the next photo is already on its way, nor where the live view is needed at once.
    private var hasTimeToGlance: Bool {
        showsNewPhotos && !library.isOpen && !importer.isOpen && desk.current == nil && !series.isRunning && !isShooting && !isHolding && camera.isSingle
            && !camera.isRecording && !focus.isOpen && !isZoomed && !neutral.isPicking && !codes.isOn && collecting == 0
    }

    private func glance(at photo: CGImage) {
        guard hasTimeToGlance else { return }
        glance = photo
        glanceEnd?.cancel()
        glanceEnd = Task {
            try? await Task.sleep(for: Self.glanceTime)
            if !Task.isCancelled { glance = nil }
        }
    }

    func endGlance() {
        glanceEnd?.cancel()
        if glance != nil { glance = nil }
    }

    func openGlance() {
        endGlance()
        if !desk.items.isEmpty { desk.show(at: 0) }
    }

    // MARK: Looking at photos

    /// The desks share one set of marks, and what is marked in one shows in the other.
    private func connectPhotos() {
        for desk in [desk, library.desk] {
            desk.onProblem = { [weak self] in self?.problem = $0 }
            desk.previewFolder = { [weak self] photo in self?.previewFolder(of: photo) ?? photo.deletingLastPathComponent().appendingPathComponent(ShootFiles.previewFolder, isDirectory: true) }
            desk.export = { [weak self] in self?.export($0) }
            desk.sendToLightroom = { [weak self] in self?.sendToLightroom($0.map(\.record)) }
        }
        desk.takesNewPhotos = true
        library.onOpen = { [weak self] in self?.restLiveViewIfHidden() }
        library.sendToLightroom = { [weak self] in self?.sendToLightroom($0) }
        library.export = { [weak self] in self?.export($0) }
        library.makePreview = { [weak self] in self?.previewed = $0 }
        library.taste.onChange = { [weak self] in
            guard let self else { return }
            for desk in [desk, library.desk] { desk.taste = library.taste.isLearned ? library.taste.taste : nil }
        }
        // What was learned before may have been read already.
        library.taste.onChange()
        library.describer.reasonToWait = { [weak self] in
            guard let self, isConnected else { return nil }
            if series.isRunning || isShooting || isHolding || ContinuousClock.now - lastArrival < .seconds(20) { return loc("Waiting while you shoot") }
            return nil
        }
        library.describer.onDescribed = { [weak self] in self?.sendWords($1, of: $0) }
        marks.onProblem = { [weak self] in self?.problem = loc("The mark is not saved. \($0.localizedDescription)") }
        marks.onChange = { [weak self] photos in
            self?.sendMarks(of: photos)
            if let self { library.taste.noticed(photos, on: [library.desk, desk], marks: marks) }
            self?.desk.count()
            self?.library.desk.count()
            self?.library.marksChanged()
        }
        marks.onAdjust = { [weak self] in self?.sendLooks(of: $0) }
        marks.onUndo = { [weak self] photos, text in
            guard let self else { return }
            (library.isOpen ? library.desk : desk).returnTo(photos, saying: text)
        }
    }

    /// Rough copies for the client stay with the shoot.
    func previewFolder(of photo: URL) -> URL {
        let shoot = library.shoot(of: photo)?.folder ?? shoot(of: photo)?.folder ?? photo.deletingLastPathComponent()
        return shoot.appendingPathComponent(ShootFiles.previewFolder, isDirectory: true)
    }

    func toggleMarking(_ set: Int) { desk.toggleMarking(set) }
    func closeReview() {
        endGlance()
        desk.close()
    }

    /// Only for shoots that go to Lightroom Classic anyway.
    private func sendMarks(of photos: [URL]) {
        var notes: [URL: PhotoMarks] = [:]
        for photo in photos where shoot(of: photo)?.sendsToLightroom == true {
            for file in files(of: photo) { notes[file] = marks[photo] }
        }
        if !notes.isEmpty { lightroom.mark(notes) }
    }

    /// Exposure, white balance and crop too, whenever they change here. What is changed in Lightroom stays until then.
    private func sendLooks(of photos: [URL]) {
        let files = photos.filter { shoot(of: $0)?.sendsToLightroom == true }.compactMap { photo in record(of: photo)?.shown.map { (photo, $0) } }
        sendLooks(files)
    }

    /// Only to the file they were made on: of a pair the RAW. The camera's JPEG beside it stays as it is.
    private func sendLooks(_ files: [(photo: URL, file: URL)]) {
        guard !files.isEmpty else { return }
        let looks = files.map { (photo: $0.photo, file: $0.file, look: marks.adjustment(of: $0.photo)) }
        Task {
            let notes = await Task.detached { looks.map { LightroomLook($0.look, of: $0.file) } }.value
            // A newer look may be on its way already.
            let current = zip(looks, notes).filter { marks.adjustment(of: $0.0.photo) == $0.0.look }
            lightroom.adjust(Dictionary(current.map { ($0.0.file, $0.1) }) { $1 })
        }
    }

    /// Captions and keywords go to Lightroom by themselves only if the photographer wants that, and only for photos that went there too.
    private func sendWords(_ words: PhotoDescription, of record: PhotoRecord) {
        guard library.describer.choices.sends, shoot(of: record.id)?.sendsToLightroom == true else { return }
        describe([record])
    }

    /// Sends what was seen in these photos to Lightroom Classic. The plug-in fills in only what is empty there.
    /// - Returns: how many had something to send.
    @discardableResult
    func describe(_ records: [PhotoRecord]) -> Int {
        var count = 0
        for record in records {
            guard let words = library.describer[record.id], !words.isEmpty else { continue }
            do {
                for file in record.files { try lightroom.describe(file, words) }
                count += 1
            } catch {
                problem = loc("The caption was not sent to Lightroom. \(error.localizedDescription)")
                break
            }
        }
        return count
    }

    /// Photos the photographer has chosen, from any shoot, with their marks.
    private func sendToLightroom(_ photos: [PhotoRecord]) {
        finishEdits()
        var notes: [URL: PhotoMarks] = [:]
        do {
            for photo in photos {
                let target = shoot(of: photo.id) ?? library.shoot(for: photo.id)
                for file in photo.files {
                    try lightroom.send(file, to: target)
                    if !marks[photo.id].isEmpty { notes[file] = marks[photo.id] }
                }
            }
            if library.describer.choices.sends { describe(photos) }
        } catch {
            problem = loc("The photos were not sent to Lightroom. \(error.localizedDescription)")
        }
        if !notes.isEmpty { lightroom.mark(notes) }
        sendLooks(photos.filter { !marks.adjustment(of: $0.id).isEmpty }.compactMap { photo in photo.shown.map { (photo.id, $0) } })
    }

    private func shoot(of photo: URL) -> Shoot? { shoots.recent.first { photo.path.hasPrefix($0.folder.path + "/") } }

    private func record(of photo: URL) -> PhotoRecord? { desk.items.first { $0.id == photo }?.record ?? library.record(photo) }
    private func files(of photo: URL) -> [URL] { record(of: photo)?.files ?? [] }

    /// Shows the photos the shoot already has, or those of today without one, so that marking can go on another time.
    private func loadPhotos() {
        guard !purchases.isBasic else { return }
        let folder = shoots.mainFolder
        Task {
            let found = await library.photos(in: folder)
            guard shoots.mainFolder == folder, !purchases.isBasic else { return }
            // Photos that arrived in the meantime are newer.
            let known = Set(found.map(\.id))
            desk.know(library.checks)
            desk.fill(desk.items.filter { !known.contains($0.id) && $0.id.path.hasPrefix(folder.path + "/") } + found.reversed().map { CullItem($0) })
        }
    }

    func showFolder() {
        if let photo = desk.current ?? desk.items.first {
            NSWorkspace.shared.activateFileViewerSelecting(photo.record.files)
        } else {
            let folder = shoots.current?.setFolder ?? shoots.root
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        }
    }

    func dismissProblem() { problem = nil }

    // MARK: Actions

    /// What the next photo will be called, as far as the camera has told.
    var nextName: String { nextName(in: shoots.current) }

    func nextName(in shoot: Shoot?) -> String {
        func amount(_ setting: CameraSetting) -> Double? { value(of: setting)?.amount }
        let now = NameDetails(taken: CameraClock.now, camera: cameraName, iso: amount(.iso).map { Int($0) }, shutter: amount(.shutterSpeed), aperture: amount(.aperture))
        return shoots.nextName(in: shoot, camera: cameraName, newest: importer.newestOnCamera, details: now)
    }

    /// A shoot with nothing but a name, and the rest as it is for every new one. Asked for again on the same day, it goes on where
    /// it was, with what was chosen for it.
    func shoot(named name: String, set: String = "") -> Shoot {
        var new = shoots.draft(sendsToLightroom: lightroom.isInstalled)
        (new.name, new.set) = (name, set)
        new.nameFolder(by: shoots.naming, began: CameraClock.now, camera: cameraName)
        guard var known = shoots.recent.first(where: { $0.folder == new.folder }) else { return new }
        if !set.isEmpty { known.set = set }
        return known
    }

    func startShoot(_ shoot: Shoot) {
        let isNew = shoot.folder != shoots.current?.folder
        if isNew {
            desk.close()
            desk.fill([])
            // Another set, another light.
            desk.lookForNew = nil
            lastPhotoImage = nil
        }
        let root = shoots.root
        shoots.start(shoot)
        library.stillShow(root)
        if isNew { loadPhotos() }
    }

    /// Changes where new shoots go. The older ones stay where they are.
    func keepShoots(in folder: URL) {
        let root = shoots.root
        shoots.keepShoots(in: folder)
        library.stillShow(root)
        lookAtSpace()
    }

    /// What Space does: takes a photo, starts the series, or stops it.
    func pressShutter(autofocus: Bool? = nil) {
        // The camera is changing over to movies or back.
        guard !isSwitchingMovie else { return }
        if camera.isRecording { return toggleMovie() }
        if series.isRunning { return series.stop() }
        guard !isQuitting else { return }
        if purchases.isBasic || series.plan.isJustOnePhoto { takePhoto(autofocus: autofocus) } else { startSeries(autofocus: autofocus) }
    }

    func startSeries(autofocus: Bool?) {
        guard purchases.allows() else { return }
        guard let session, isConnected, !isShooting, !focus.isMoving else { return }
        if let reason = series.plan.problem(on: camera) {
            problem = loc("The series did not start. \(reason)")
            return
        }
        problem = nil
        closeReview()
        let plan = series.plan
        log.add(.event, "Series started: \(plan.photos.map { "\($0) photos" } ?? "without an end")")
        let kind = [SeriesPlan.Shot.stack: loc("Stack"), .bracket: loc("Bracket")][plan.shot]
        seriesFolders = kind.flatMap {
            plan.ownFolders.contains(plan.shot) ? SeriesFolders(kind: $0, size: plan.photosInRound, in: shoots.folder) : nil
        }
        series.onPress = { [weak self] in if let self { coming.pressed(on: camera) } }
        series.run(on: session, autofocus: autofocus ?? usesAutofocus) { [weak self] last, fault in
            guard let self else { return }
            if last.started > 0 { coming.released(on: camera, exposure: plan.shot == .bulb ? plan.bulbSeconds : nil) }
            seriesFolders?.limit = last.taken
            log.add(.event, "Series ended after \(last.taken) photos")
            if self.session !== session {
                if last.taken != plan.photos { problem = loc("The series stopped after \(last.taken) photos, because the connection was lost.") }
            } else if let fault {
                problem = loc("The series stopped after \(last.taken) photos. \(fault.localizedDescription)")
            } else if last.unfocused > 0 {
                problem = loc("\(last.unfocused) of \(last.taken) photos were taken although the camera could not focus.")
            }
        }
    }

    /// In a continuous drive mode the camera fires for as long as the shutter is held.
    private var holdsForBurst: Bool { !camera.isRecording && camera.isContinuous && series.plan.isJustOnePhoto && !series.isRunning }

    /// - Returns: false when holding means nothing now, and a press should take one photo.
    @discardableResult
    func shutterHeld(autofocus: Bool? = nil) -> Bool {
        guard holdsForBurst, let session, isConnected, !isShooting, !isSwitchingMovie, !isQuitting else { return false }
        isShooting = true
        coming.pressed(on: camera)
        isHolding = true
        problem = nil
        closeReview()
        hold = Task {
            do {
                try await session.holdShutter(autofocus: autofocus ?? usesAutofocus)
            } catch {
                coming.failed()
                problem = loc("No photo was taken. \(error.localizedDescription)")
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
            coming.released(on: camera)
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
    /// - Returns: what will have gone wrong once the camera has taken the photo. Nil if it cannot take one now.
    @discardableResult
    func takePhoto(autofocus: Bool? = nil) -> Task<(any Error)?, Never>? {
        guard let session, isConnected, !isShooting, !camera.isRecording, !isSwitchingMovie, !isQuitting else { return nil }
        isShooting = true
        coming.pressed(on: camera)
        awake.used()
        problem = nil
        closeReview()
        let began = ContinuousClock.now
        shutterTimes = [began]
        if firesAll {
            for side in others where side.isReady {
                let shot = side.takePhoto(autofocus: autofocus ?? usesAutofocus)
                Task {
                    do { try await shot.value } catch {
                        report(loc("\(side.name) took no photo. \(error.localizedDescription)"))
                    }
                }
            }
        }
        return Task {
            var fault: (any Error)?
            do {
                try await session.takePhoto(autofocus: autofocus ?? usesAutofocus)
                coming.released(on: camera)
                timings.add(.shutter, since: began)
            } catch {
                fault = error
                coming.failed()
                shutterTimes.removeAll()
                problem = loc("No photo was taken. \(error.localizedDescription)")
                canSkipFocus = error as? CameraError == .notFocused
            }
            notes = await session.notes
            isShooting = false
            return fault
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
                problem = stops ? loc("The camera did not stop recording. Stop it with its own button. \(error.localizedDescription)")
                    : loc("The camera did not start recording. \(error.localizedDescription)")
            }
            if self.session === session { camera = await session.status }
            isSwitchingMovie = false
        }
    }

    func toggleLiveRecording() {
        if recorder.since != nil { return stopLiveRecording() }
        guard hasFrame else { return }
        let time = Date().formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                              timeZone: .current, calendar: .current))
        let place = shoots.place(for: "Live \(time).mov", camera: loc("Live view"))
        let name = place.slot == nil ? place.fileName : shoots.name(of: place, NameDetails(taken: Date(), camera: cameraName))
        recorder.onFault = { [weak self] in self?.stopLiveRecording() }
        recorder.start(in: place.folder, as: name, turnedBy: turn.rawValue)
        stayAwake()
    }

    private func stopLiveRecording() {
        guard recorder.since != nil else { return }
        let shoot = shoots.current
        Task {
            do {
                if let (url, fault) = try await recorder.stop() {
                    log.add(.event, "The live view is saved as \(url.lastPathComponent)")
                    copies.add(url, of: shoot)
                    if let fault { problem = loc("The recording of the live view ended early. What was recorded until then is saved as \(url.lastPathComponent). \(fault.localizedDescription)") }
                }
            } catch {
                problem = loc("The recording of the live view was not saved. \(error.localizedDescription)")
            }
            stayAwake()
        }
    }

    /// What a control should show: the value on its way, or else the camera's own.
    func value(of setting: CameraSetting) -> SettingValue? { wanted[setting] ?? camera.values[setting] }

    private func valuesChanged() {
        if let new = value(of: .mode), new != mode {
            let isFirst = mode == nil
            mode = new
            if !isFirst { onMode(new, self) }
        }
        if holdsNews { hasNews = true } else { objectWillChange.send() }
    }

    /// What a photo would be taken with, also where the camera chooses.
    func inUse(_ setting: CameraSetting) -> SettingValue? { wanted[setting] ?? camera.inUse(setting) }

    /// A fast drag asks for many values. Only the newest is sent once the camera has taken the last.
    func set(_ setting: CameraSetting, to value: SettingValue) {
        guard let session, isConnected else { return }
        // A dial never lags behind the hand.
        if setting != .mode { holdsNews = false }
        wanted[setting] = value
        awake.used()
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
                    // The camera confirms with an event. Without one, its own value counts. What is on screen can be older
                    // than the answer, so there is always time for the news to get here.
                    try await Patience.wait(.milliseconds(500), every: .milliseconds(10)) { wanted[setting] != next || camera.values[setting] == next }
                    guard wanted[setting] == next else { continue }
                    // Said without a message on screen, because some values follow a moment later.
                    if camera.values[setting] != next {
                        log.add(.problem, "\(setting.title) was set to \(next.name), but the camera says \(camera.values[setting]?.name ?? "nothing") in \(camera.values[.mode]?.name ?? "an unknown mode").")
                    }
                    break
                }
            } catch is CancellationError {
            } catch {
                problem = loc("\(setting.title) was not changed. \(error.localizedDescription)")
            }
        })
    }

    /// Empty when only the camera's own dial can change the mode.
    var shootingModes: [SettingValue] { camera.choices[.mode] ?? [] }

    /// Nil at the end of the steps.
    var nextZoom: Double? { isZoomed ? Self.zoomFactors.first { $0 > zoomFactor } : Self.zoomFactors[0] }
    var previousZoom: Double? { Self.zoomFactors.last { $0 < zoomFactor } }

    /// One step closer each time, and then back to the whole picture.
    func toggleZoom() { Task { await zoom(to: nextZoom, at: isZoomed ? zoomCenter : focus.lastPlace) } }

    /// Closes the lens to the aperture of the photo, as the button beside the lens does, or opens it again.
    func toggleDepth() {
        guard let session, isConnected else { return }
        let shows = !showsDepth
        Task {
            do {
                try await session.previewDepth(shows)
                showsDepth = shows
                awake.used()
            } catch {
                problem = loc("The depth of field was not shown. \(error.localizedDescription)")
            }
        }
    }

    /// - Parameters:
    ///   - factor: nil shows the whole picture.
    ///   - place: what to magnify, as fractions of the whole picture. Nil is the middle.
    func zoom(to factor: Double?, at place: CGPoint?) async {
        guard let session, isConnected else { return }
        let center = Self.zoomCenter(near: place ?? CGPoint(x: 0.5, y: 0.5), by: factor ?? 1)
        do {
            try await session.zoom(Int(factor ?? 1), center: factor == nil ? nil : turn.sent(center))
            awake.used()
            if let factor { (zoomFactor, zoomCenter) = (factor, center) }
            isZoomed = factor != nil
        } catch {
            problem = loc("This camera did not zoom its live view. \(error.localizedDescription)")
        }
    }

    /// Moves the magnified part. A fast drag sends only the newest place.
    func moveZoom(to place: CGPoint) {
        guard let session, isZoomed else { return }
        zoomCenter = Self.zoomCenter(near: place, by: zoomFactor)
        guard zoomMove == nil else { return }
        zoomMove = Task {
            var sent: CGPoint?
            while isZoomed, sent != zoomCenter, self.session === session {
                sent = zoomCenter
                try? await session.zoom(Int(zoomFactor), center: turn.sent(zoomCenter))
            }
            zoomMove = nil
        }
    }

    /// The magnified part cannot go past the edge.
    private static func zoomCenter(near place: CGPoint, by factor: Double) -> CGPoint {
        let edge = 0.5 / factor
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
                problem = loc("The camera did not give its shutter count. \(error.localizedDescription)")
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
            if self.session === session { problem = loc("The camera settings were not brought back. \(error.localizedDescription)") }
            return []
        }
    }

    /// For pickers. Nil is a value that the camera does not offer.
    func choice(of setting: CameraSetting) -> Binding<SettingValue?> {
        Binding(get: { self.value(of: setting) }, set: { if let new = $0 { self.set(setting, to: new) } })
    }

    /// Moves a setting along the list of values the camera offers.
    func step(_ setting: CameraSetting, by offset: Int) {
        let scale = camera.scale(of: setting)
        guard camera.canTurn(setting), let index = place(of: setting) else { return }
        let target = min(max(index + offset, 0), scale.count - 1)
        // On Auto, the first step locks a value even where the scale ends.
        if target != index || isAutomatic(setting) { set(setting, to: scale[target]) }
    }

    /// One step along the RAWs or the JPEG sizes, which the camera has in one list.
    func stepFormat(raw: Int = 0, jpeg: Int = 0) {
        guard let offered = camera.choices[.quality], let value = value(of: .quality) else { return }
        let format = PhotoFormat(value)
        func next(_ names: [String], _ now: String?, _ step: Int) -> String? {
            let all = [nil] + names
            return all[min(max((all.firstIndex(of: now) ?? 0) + step, 0), all.count - 1)]
        }
        let new = raw != 0 ? format.with(raw: next(PhotoFormat.raws(in: offered), format.raw, raw), in: offered)
            : format.with(jpeg: next(PhotoFormat.jpegs(in: offered), format.jpeg, jpeg), in: offered)
        if let new, new != value { set(.quality, to: new) }
    }

    /// Where the dial of a setting stands.
    func place(of setting: CameraSetting) -> Int? {
        camera.place(of: inUse(setting), on: setting) ?? (camera.canBeAuto(setting) ? camera.place(of: .auto, on: setting) : nil)
    }

    /// Whether a setting is left to the camera, or is about to be.
    func isAutomatic(_ setting: CameraSetting) -> Bool { wanted[setting].map(\.isAuto) ?? camera.isAutomatic(setting) }

    /// Hands one setting back to the camera, like the trash button on its body.
    func reset(_ setting: CameraSetting) {
        if let value = camera.resetValue(of: setting), value != self.value(of: setting) { set(setting, to: value) }
    }

    func resetExposure() { (CameraStatus.exposure + [.exposureCompensation]).forEach(reset) }

    private var measuring: Task<Void, Never>?
    private var measured = ContinuousClock.now - .seconds(60)

    /// Has the camera say what it chooses now: a moment after the last change, or when someone looks at such a dial.
    func measureLight() {
        guard camera.abilities.contains(.meter), CameraStatus.exposure.contains(where: camera.isAutomatic) else { return }
        measuring?.cancel()
        measuring = Task {
            try? await Task.sleep(for: .milliseconds(250))
            // A photo measures by itself, and nothing may come between it and the button.
            guard !Task.isCancelled, let session, isConnected, !isShooting, !series.isRunning, !camera.isRecording, !isSwitchingMovie, !focus.isMoving else { return }
            measured = .now
            await session.measureLight()
        }
    }

    /// The pointer or a finger is on a dial that the camera turns.
    func lookedAt(_ setting: CameraSetting) {
        guard isAutomatic(setting), camera.isUnmeasured || ContinuousClock.now - measured > .seconds(3) else { return }
        measureLight()
    }

    /// The ISO of the last photo, for a camera that does not say which one it would choose.
    var lastISO: Int? { isAutomatic(.iso) && camera.metered[.iso] == nil ? shotISO : nil }
    @Published private var shotISO: Int?

    /// Keeps the value that the camera has chosen now.
    func lock(_ setting: CameraSetting) {
        guard isAutomatic(setting) else { return }
        if let place = place(of: setting) { set(setting, to: camera.scale(of: setting)[place]) }
    }

    /// Whether macOS has told the app about a camera on USB. The simulated one needs no permission.
    var isCameraAnnounced: Bool { Storage.isTryout || finder.hasFound }

    /// Starts looking for the camera from the beginning, as unplugging it would.
    func lookAgain() {
        guard session == nil, demo == nil else { return }
        reconnects = 0
        problem = nil
        status = loc("Looking for the camera…")
        finder.lookAgain()
        wireless.lookAgain()
    }

    /// The camera speaks a known language, but nobody has tried it with this app. Said once for each model.
    private func tellUntried(_ name: String) {
        var told = Storage.defaults.stringArray(forKey: "untriedCameras") ?? []
        guard !told.contains(name) else { return }
        told.append(name)
        Storage.defaults.set(told, forKey: "untriedCameras")
        problem = loc("Clickstop has not been tried with the \(name) yet. You can go on: it offers what the camera says it can do\(camera.keepsPhotosOnCard ? loc(", and every photo also stays on the memory card") : ""). Take a few test photos first.")
    }

    /// Said once for each model, because photographers count on the card.
    private func tellWherePhotosAre(_ name: String) {
        guard !camera.keepsPhotosOnCard else { return }
        var told = Storage.defaults.stringArray(forKey: "camerasWithoutCard") ?? []
        guard !told.contains(name) else { return }
        told.append(name)
        Storage.defaults.set(told, forKey: "camerasWithoutCard")
        let news = loc("The \(name) sends its photos only to the Mac while Clickstop controls it. They are not on its memory card. Settings > Files can save each one to a second drive too.")
        problem = problem.map { "\($0) \(news)" } ?? news
    }

    /// For the top of a copied log.
    var summary: String {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        let app = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unpackaged"
        return "Clickstop \(app), macOS \(system), \(cameraName ?? "no camera"), \(linkName ?? "no USB link")"
    }

    func copyReport() {
        Task {
            if let session { notes = await session.notes }
            writeReport()
        }
    }

    private func writeReport() {
        NSPasteboard.general.clearContents()
        var lines = [cameraName ?? "No camera", "Connection: \(linkName ?? "unknown")"] + finder.notes + notes
        lines.append("Rotation: \(turn.rawValue), \(followsCamera ? "with the camera" : "by hand"), camera \(rotation.held.map { "held for \($0.rawValue)" } ?? "said nothing")"
            + "\(rotation.isSteep ? ", steep" : "")\(rotation.isReversed ? ", reversed" : ""), photos \(photoTurns.isEmpty ? "none" : photoTurns.joined(separator: ", "))")
        lines.append("Shutter count: \(camera.shutterCount.map { "\($0)" } ?? "not given"), photo file: \(photoTotal.map(String.init) ?? "not given")")
        lines.append("Last photo: \(lastExposure)")
        lines += CameraSetting.allCases.map { setting in
            "\(setting.title): \(camera.values[setting]?.name ?? "not given"), \(camera.choices[setting]?.count ?? 0) choices"
                + (camera.metered[setting].map { ", metered \($0.value.name)\($0.isLive ? "" : " (resting)")" } ?? "")
        }
        NSPasteboard.general.setString((lines + [timings.report]).joined(separator: "\n"), forType: .string)
    }

    // MARK: Staying ready

    private func stayAwake() {
        let isWorking = series.isRunning || recordingSince != nil || recorder.since != nil || moviePart != nil || (isConnected && (hasOwn(toCopy) || phone.page.isOn))
        awake.keep(for: isWorking ? .work : isConnected ? .connection : .nothing)
        if isConnected, !series.isRunning { awake.used() }
    }

    private func batteryChanged() {
        guard let level = camera.battery else { return }
        if level > 25 { hasWarnedOfBattery = false }
        guard level <= 10, !hasWarnedOfBattery else { return }
        hasWarnedOfBattery = true
        problem = loc("The camera's battery is almost empty. Change it before the next photos.")
    }

    var hasLowBattery: Bool { camera.battery.map { $0 <= 25 } ?? false }

    private func lookAtSpace() { space.look(at: [shoots.current?.root ?? shoots.root] + (importer.secondRoot.map { [$0] } ?? [])) }

    private func report(less room: DriveRoom) {
        guard !purchases.isBasic else { return }
        let photos = room.photos == 1 ? loc("1 more photo") : loc("\(room.photos.formatted()) more photos")
        problem = room.level == .almostFull
            ? loc("\(room.name) is almost full, with room for \(photos). After that, photos stay on the memory card only.")
            : loc("\(room.name) has room for about \(photos).")
    }

    /// What could end the planned series early.
    var seriesDoubts: [String] { doubts(about: series.plan) }

    func doubts(about plan: SeriesPlan) -> [String] {
        var doubts: [String] = []
        let time = plan.duration(on: camera)
        // A plan without an end counts as a long one.
        let needed = plan.isJustOnePhoto ? 0 : (time ?? .infinity) > 3600 ? 50 : (time ?? .infinity) > 300 ? 25 : 10
        if let battery = camera.battery, battery <= needed {
            doubts.append(loc("The camera's battery is at about \(battery)%. It may not last."))
        }
        if let room = space.fullest, let photos = plan.photos, photos > room.photos {
            doubts.append(loc("\(room.name) has room for about \(room.photos.formatted()) photos."))
        }
        return doubts
    }

    // MARK: Ending

    var hasPhotosOnTheWay: Bool {
        // Right after connecting, the photos that waited are not being copied yet.
        let isWaiting = isConnected && (toCopy + rawHold.items).contains { $0.camera == cameraName }
        return isShooting || series.isRunning || isCopying || toShow > 0 || isWaiting || coming.areExpected() || others.contains(where: \.hasPhotosOnTheWay)
    }

    /// Every photo that is announced and not on the Mac, whichever camera took it.
    var photosNotSaved: Int { Set((toCopy + rawHold.items).map(\.pair)).count + others.reduce(0) { $0 + $1.photosWaiting } }

    /// Ends a series and a held shutter, and saves every photo that was taken before the app quits. If none has come in for a
    /// minute, the rest stays on the card.
    func saveLastPhotos() async {
        isQuitting = true
        series.stop()
        shutterLetGo()
        var left = photosNotSaved, end = ContinuousClock.now + .seconds(60)
        while hasPhotosOnTheWay, ContinuousClock.now < end {
            if finishing != left { finishing = left }
            try? await Task.sleep(for: .milliseconds(50))
            guard photosNotSaved != left else { continue }
            (left, end) = (photosNotSaved, .now + .seconds(60))
        }
    }

    /// The app does not quit after all.
    func stay() { (isQuitting, finishing) = (false, nil) }

    /// Returns the camera to normal before the app quits.
    func shutDown() async {
        let session = self.session
        await importer.finish()
        _ = try? await recorder.stop()
        client.page.stop()
        phone.page.stop()
        cancelWork()
        voice.stop()
        await library.mover.stop()
        library.describer.save()
        awake.keep(for: .nothing)
        marks.tidy()
        await library.copier.stop()
        await shower?.value
        await lightroom.finish()
        await copies.finish()
        await session?.close()
        for side in others {
            await side.pause()
            await side.session.close()
        }
        finder.closeAll()
        wireless.stop()
    }

    /// Starts the connection again after a fault, without anyone touching the cable.
    private func recover(_ session: any RemoteCamera, from error: any Error) async {
        // Several tasks notice the same fault. The first one handles it.
        guard self.session === session else { return }
        if ContinuousClock.now - connectedAt > .seconds(5) { reconnects = 0 }
        let name = cameraName
        await forget(session, loc("Reconnecting to the camera…"))
        // A camera that still answers can be left in a good state first.
        if !CameraError.isLinkLost(error) { await close(session, of: name) }
        reconnect(after: error)
    }

    /// - Parameter id: the camera, if it never came on screen.
    private func reconnect(_ id: CameraID? = nil, after error: any Error) {
        guard session == nil else { return }
        let id = shown?.name ?? id
        reconnects += 1
        let wait = min(pow(2, Double(reconnects - 1)), 8)
        if let demo {
            goAway(loc("Reconnecting to the camera…"))
            Task {
                try? await Task.sleep(for: .seconds(wait))
                connect("Demo camera", demo)
            }
            return
        }
        // Over Wi-Fi it can be away for as long as someone walks around with it.
        let isHopeless = error as? CameraError == .notControllable
        if !isHopeless, (reconnects <= 6 || CameraError.isLinkLost(error)) && wireless.reopen(id, after: wait) || reconnects <= 6 && finder.reopen(id, after: wait) {
            goAway(loc("Reconnecting to the camera…"))
            return
        }
        finder.release(id)
        wireless.release(id)
        shown = nil
        reconnects = 0
        goAway(isHopeless ? loc("This camera cannot be controlled.") : isWireless ? loc("Connection lost. Turn the camera off and on, and choose Camera > Connect over Wi-Fi.")
            : loc("Connection lost. Unplug the camera and plug it in again."))
        problem = error.localizedDescription
    }

    private static let unplugged = loc("Check the cable. You can go on shooting onto the card, and Clickstop copies those photos later.")
    private static let unpluggedWithoutCard = loc("Check the cable. You can go on shooting onto the card, and import those photos from it later.")
    private static let unpluggedInBasic = loc("Check the cable. You can go on shooting onto the card.")
    private static let ended = loc("The Wi-Fi connection was ended. Choose Camera > Connect over Wi-Fi to start it again.")

    /// A camera on the cable. If it was on Wi-Fi until now, it changes over once nothing would be cut off: the cable is faster,
    /// and a camera must never be led from two sides.
    func plugged(_ id: CameraID, _ driver: CameraDriver) {
        guard wireless.isConnected(id) else { return found(id, driver) }
        Task {
            while isConnected, shown?.name == id, !canSwitchCamera { try? await Task.sleep(for: .milliseconds(100)) }
            changingOver.insert(id)
            defer { changingOver.remove(id) }
            wireless.release(id)
            await disconnect(id)
            log.add(.event, "\(id) changes over from Wi-Fi to the cable")
            found(id, driver)
        }
    }

    /// Ends a connection on purpose, after the photos that are on their way.
    private func disconnect(_ id: CameraID) async {
        if let side = others.first(where: { $0.id == id }) {
            others.removeAll { $0 === side }
            keep(await side.pause(), of: side)
            await side.session.close()
            return keep(await side.lastPhotos(), of: side)
        }
        guard let session, shown?.name == id else { return }
        while coming.areExpected(), self.session === session { try? await Task.sleep(for: .milliseconds(50)) }
        let name = cameraName, loops = work
        loops.forEach { $0.cancel() }
        for loop in loops { await loop.value }
        while isCopying, self.session === session { try? await Task.sleep(for: .milliseconds(50)) }
        guard self.session === session else { return }
        shown = nil
        await forget(session, Self.ended)
        await close(session, of: name)
    }

    /// Before it ends, the camera is asked for news once more. A photo that it announces only then waits for the next connection.
    private func close(_ session: any RemoteCamera, of name: String?) async {
        await session.close()
        enqueue(await session.takePendingObjects(), from: session, of: name)
    }

    func disconnected(_ id: CameraID) {
        if let side = others.first(where: { $0.id == id }) {
            others.removeAll { $0 === side }
            let left = side.photosWaiting
            problem = loc("\(side.name) was unplugged.") + (left == 0 ? "" : left == 1 ? loc(" 1 photo is copied when it is back.") : loc(" \(left) photos are copied when it is back."))
            lose(side)
            return
        }
        if heldCamera == id { heldCamera = nil }
        guard isOnScreen(id) else { return }
        reconnects = 0
        shown = nil
        let words = isWireless ? Self.ended : purchases.isBasic ? Self.unpluggedInBasic : session?.showsCard == false ? Self.unpluggedWithoutCard : Self.unplugged
        guard let session else {
            goAway(words)
            return
        }
        Task { await forget(session, words) }
    }

    /// Lets go of a connection, but keeps what the next one needs.
    private func forget(_ session: any RemoteCamera, _ message: String) async {
        let camera = cameraName
        lastFrame = frame ?? lastFrame
        // A RAW that waits for its JPEG goes on waiting: both come back together.
        losses += 1
        for index in toCopy.indices { toCopy[index].isFromLostConnection = true }
        reset(message)
        goAway(message)
        guard let camera else { return }
        lostAt = lostAt ?? CameraClock.now
        lostCamera = camera
        lostSessions[camera] = session
        // Announced in the last moment, and not taken over yet.
        enqueue(await session.takePendingObjects(), from: session, of: camera)
        copyWithoutCamera(from: session, of: camera)
    }

    /// Photos that can only be copied when their camera is back. While Clickstop tries to connect, it is still away, and
    /// another camera may have taken its place.
    var photosOnlyInCamera: Int { Set((toCopy + rawHold.items).filter { !isConnected || $0.camera != cameraName }.map(\.pair)).count }

    /// What is said while there is no camera, with the photos that wait for it.
    private func goAway(_ message: String) { (awayMessage, status) = (message, message + waitingNote) }

    private var waitingNote: String {
        switch toCopy.count {
        case 0: ""
        case 1: loc(" 1 photo is copied when the camera is back.")
        default: loc(" \(toCopy.count) photos are copied when the camera is back.")
        }
    }

    private func reset(_ message: String) {
        cancelWork()
        stopLiveRecording()
        importer.disconnect()
        importer.cardlessCamera = nil
        cameraName = nil
        link = nil
        isSilent = false
        frame = nil
        liveViewFault = nil
        photoTotal = nil
        shotISO = nil
        isReadingShutterCount = false
        isZoomed = false
        showsDepth = false
        camera = CameraStatus()
        isShooting = false
        recordingSince = nil
        isHolding = false
        holdEnd?.cancel()
        series.stop()
        focus.reset()
        neutral.isPicking = false
        isCopying = false
        coming = ComingPhotos()
        status = message
    }

    private func cancelWork() {
        work.forEach { $0.cancel() }
        work.removeAll()
        shutterTimes.removeAll()
        session = nil
    }

    nonisolated private static func read(_ url: URL) async -> Data? {
        try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    /// Reads what the camera wrote about a photo that has just arrived.
    nonisolated private static func record(of file: URL, id: URL, beside known: PhotoRecord?) async -> PhotoRecord {
        let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        var record = known ?? PhotoRecord(id: id, files: [], size: 0, modified: values?.contentModificationDate ?? Date())
        if !record.files.contains(file) {
            record.files.append(file)
            record.size += values?.fileSize ?? 0
        }
        // A RAW says more than its JPEG.
        if record.facts == nil || PhotoKinds.isRaw(file) { record.facts = PhotoFile(file)?.facts ?? record.facts }
        return record
    }

    nonisolated private static func picture(of file: URL) async -> CGImage? { PhotoDecoder.picture(of: file, maxPixels: 1620) }

    /// Unpacks a live view picture, measures it and draws the assistants into it.
    nonisolated private static func draw(_ jpeg: Data, _ turn: LiveTurn, with tools: ImageTools, zone: ClosedRange<Int>?, probe: CGPoint?,
                                         wish: ScopeWish?) async -> (image: CGImage, patch: Patch?, reading: ScopeReading?)? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = canvas(width: turn.isSideways ? image.height : image.width,
                                   height: turn.isSideways ? image.width : image.height, space: image.colorSpace) else { return nil }
        let (width, height) = (context.width, context.height)
        // Core Graphics counts from the bottom, where turning right is a negative angle.
        context.translateBy(x: turn == .left || turn == .half ? CGFloat(width) : 0, y: turn == .right || turn == .half ? CGFloat(height) : 0)
        context.rotate(by: -CGFloat(turn.rawValue) * .pi / 180)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let memory = context.data else { return nil }
        let count = width * height * 4
        let pixels = UnsafeMutableBufferPointer(start: memory.bindMemory(to: UInt8.self, capacity: count), count: count)
        // Measured before the assistants change the colors.
        let patch = probe.map { LiveImage.patch(at: ($0.x, $0.y), in: pixels, width: width, height: height) }
        let reading = wish.map { ScopeReading(of: PhotoPixels(rgba: UnsafePointer(pixels.baseAddress!), row: width * 4, width: width, height: height), $0) }
        LiveImage.apply(tools, zone: zone, to: pixels, width: width, height: height)
        return context.makeImage().map { ($0, patch, reading) }
    }

    /// Red, green, blue and an unused byte. Falls back to sRGB for a grayscale or unknown picture.
    nonisolated private static func canvas(width: Int, height: Int, space: CGColorSpace?) -> CGContext? {
        let color = space.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                         space: color, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }
}

private struct UnknownPhoto: LocalizedError {
    var errorDescription: String? { loc("The camera did not recognize it after reconnecting.") }
}

/// Counts the parts of a movie, which come one after the other.
private final class Count: @unchecked Sendable {
    private var value = 0
    func next() -> Int { defer { value += 1 }; return value }
}

/// A photo that the camera has announced and that is not on the Mac yet.
private struct WaitingPhoto: Identifiable {
    let id = UUID()
    let object: CameraObject
    let place: Place
    let camera: String?
    /// The same for the RAW and the JPEG of a photo.
    var pair: String { "\(camera ?? "")/\((object.fileName as NSString).deletingPathExtension)" }
    /// The camera's name for the photo may have changed since, so it is checked first.
    var isFromLostConnection = false
    /// Taken with the camera's own button while the cable was out.
    var isCollected = false
}
