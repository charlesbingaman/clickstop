import Foundation

/// Remote control of one Sony camera whose USB connection is set to PC Remote.
///
/// Three things differ from a Canon. The camera reports everything at once and only when asked, so it is asked often.
/// Bodies up to 2019 cannot be given a shutter speed, aperture, ISO or compensation, only told to turn the dial by some
/// steps. And a new photo waits in the camera's memory, on older bodies nowhere else, so it is fetched before anything
/// else is done and kept here until it is safely stored.
public actor SonySession: RemoteCamera {
    let transport: any PTPTransport
    private(set) var info = DeviceInfo() { didSet { translated = nil } }
    private(set) var abilities = SonyAbilities()
    private(set) var entries: [UInt16: SonyEntry] = [:]
    private(set) var reportOrder: [UInt16] = []
    private(set) var dials: [SonyProperty: SonyDial] = [:] { didSet { if dials != oldValue { translated = nil } } }
    /// `entries` in plain words. It is asked for many times a second and seldom changes.
    var translated: CameraStatus?
    private var previous: SonySession?
    private var isOpen = false
    private var openedAt = ContinuousClock.now

    /// Photos that were fetched from the camera and that nobody has stored yet, by the handle they got here.
    private(set) var held: [UInt32: (info: CameraObject, data: Data)] = [:]
    private var pendingObjects: [CameraObject] = []
    private var nextHandle = UInt32.random(in: 0x0100_0000...0x3FFF_FFFF)
    private var fetching: Task<Void, any Error>?
    /// More than this waits in the camera, where a burst fills up memory just the same.
    private static let roomForPhotos = 1 << 30

    private var reading: Task<Void, any Error>?
    private var readAt: ContinuousClock.Instant?
    /// Until when the camera is asked more often, because something is about to happen.
    private var busyUntil = ContinuousClock.now

    private var targets: [SonyProperty: Int64] = [:]
    private var turning: [SonyProperty: Task<Void, any Error>] = [:]
    /// How the dials of this body answer to more than one step at once.
    private var turns = Turns.jump
    private enum Turns { case jump, oneByOne }
    /// Set for a dial that counts the other way round than expected.
    private var reversed: Set<SonyProperty> = []

    private(set) var isPressed = false
    private(set) var isBulbOpen = false
    /// To go back to from Bulb.
    var speedBeforeBulb: Int64?
    /// The focus mode to return to after photos that must not focus.
    private var focusModeBefore: Int64?
    private var focusReturn: Task<Void, Never>?
    private var destinationBefore: Int64?
    private var isLensZooming = false
    private var lensStop: Task<Void, Never>?
    private var liveViewNeedsIntroduction = true
    private var liveViewRefusals = 0
    /// Whether a picture came since the camera last refused one.
    private var liveViewRuns = false
    private var liveViewRestsUntil = ContinuousClock.now

    /// How often the camera has stalled the cable, and the work of getting it to answer again.
    private(set) var stalls = 0
    private var clearing: Task<Void, Never>?

    /// For the timing report.
    private(set) var openSteps: [(name: String, duration: Duration)] = []
    private(set) var lastShot = ""
    private(set) var fetches: [String] = []
    private(set) var turnNotes: [String] = []
    private(set) var liveViewNote = ""

    /// - Parameter previous: the lost session that this one follows. It can still have photos that were not stored, and the
    ///   camera can still have its shutter held.
    public init(transport: any PTPTransport, following previous: SonySession? = nil) {
        self.transport = transport
        self.previous = previous
    }

    // MARK: Connection

    public func open() async throws {
        let wasPressed = await previous?.isPressed == true, wasOpen = await previous?.isBulbOpen == true
        var mark = ContinuousClock.now
        func finish(_ step: String) {
            openSteps.append((step, ContinuousClock.now - mark))
            mark = .now
        }
        do {
            try await run(SonyOperation.connect, [1, 0, 0], busyRetries: 40)
        } catch CameraError.refused(_, PTPResponse.operationNotSupported) {
            // In its other USB modes it speaks only the common part of the language.
            throw CameraError.wrongConnection
        }
        try await run(SonyOperation.connect, [2, 0, 0], busyRetries: 40)
        // Right after it was plugged in, a camera can answer with nothing.
        for attempt in 1...20 {
            let reply = try await run(SonyOperation.getAbilities, [UInt32(SonyProtocol.values.rawValue), 1], busyRetries: 40)
            if let found = SonyAbilities(reply.data), !found.properties.isEmpty { abilities = found }
            if !abilities.properties.isEmpty || attempt == 20 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard !abilities.properties.isEmpty else { throw CameraError.malformedReply }
        try await run(SonyOperation.connect, [3, 0, 0], busyRetries: 40)
        finish("take control")
        // Without this the camera still works.
        info = (try? await run(PTPOperation.getDeviceInfo).data).flatMap(DeviceInfo.init) ?? DeviceInfo()
        finish("read abilities")
        isOpen = true
        openedAt = .now
        for _ in 0..<40 {
            try await read()
            // An A5100 lists everything at once, but with zeros for the first moments. No camera has an ISO of zero.
            if value(.mode) != nil, let iso = property(for: .iso).flatMap(value), iso != 0 { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        finish("read settings")
        if wasPressed || wasOpen { await letGo() }
        if speaks == .values { await prepareNewBody() }
        finish("prepare")
        // Last, because the previous session has to keep them if this one does not come about.
        if let previous { (held, pendingObjects, nextHandle) = await previous.handOver() }
        previous = nil
    }

    var speaks: SonyProtocol { abilities.version >= SonyProtocol.values.rawValue ? .values : .steps }

    /// A body from 2020 on can be told more.
    private func prepareNewBody() async {
        if value(.priority) == 0 || value(.priority) == 2 { try? await write(.priority, 1) }
        // On the card as well as to the computer, so that no photo exists only once.
        if let destination = entries[SonyProperty.destination.rawValue], destination.value != 0x11, destination.choices.contains(0x11) {
            do {
                try await write(.destination, 0x11)
                destinationBefore = destination.value
            } catch {}
        }
        if value(.computerSize) == 2 { try? await write(.computerSize, 1) }
    }

    /// What the next session needs from this one.
    private func handOver() -> ([UInt32: (info: CameraObject, data: Data)], [CameraObject], UInt32) {
        defer { (held, pendingObjects) = ([:], []) }
        return (held, pendingObjects, nextHandle)
    }

    public func close() async {
        guard isOpen else { return await transport.end() }
        if isBulbOpen { try? await endBulb() } else if isPressed { await letGo() }
        if status.isRecording { try? await stopMovie() }
        if isLensZooming { try? await zoomLens(.stop) }
        lensStop?.cancel()
        focusReturn?.cancel()
        await returnFocusMode()
        if let destinationBefore { try? await write(.destination, destinationBefore) }
        isOpen = false
        await transport.end()
    }

    /// A camera on PC Remote stays awake by itself while it is asked for its settings.
    public func keepAwake() async throws {}
    public var isShuttingDown: Bool { false }

    // MARK: What the camera reports

    func value(_ property: SonyProperty) -> Int64? { entries[property.rawValue]?.value }
    func entry(_ property: SonyProperty) -> SonyEntry? { entries[property.rawValue] }

    /// Asks the camera only as often as something can have changed: the caller has other things to do in between.
    public func pollEvents() async throws {
        let pause: Duration = .now < busyUntil ? .milliseconds(20) : .milliseconds(100)
        if let readAt, .now - readAt < pause { return }
        try await read()
        try await fetchPhotos()
    }

    /// One question at a time, and whoever asks meanwhile gets the same answer.
    func read() async throws {
        if let reading { return try await reading.value }
        let task = Task {
            let reply = try await run(SonyOperation.getProperties, busyRetries: 40)
            guard let report = SonyReport(reply.data) else { throw CameraError.malformedReply }
            take(report)
        }
        reading = task
        defer { if reading == task { reading = nil } }
        try await task.value
    }

    /// An answer to a question that is asked only now. One that is under way can still tell of a photo that is gone since.
    private func readAgain() async throws {
        if let old = reading {
            _ = try? await old.value
            if reading == old { reading = nil }
        }
        try await read()
    }

    private func take(_ report: SonyReport) {
        readAt = .now
        // One that ended early must not make the rest disappear.
        let latest = report.isWhole ? report.entries : entries.merging(report.entries) { $1 }
        guard latest != entries else { return }
        let isOther = [.mode, .focalLength].contains { latest[$0.rawValue]?.value != value($0) }
        // What it refused before may work in the new one.
        if latest[SonyProperty.mode.rawValue]?.value != value(.mode) { (liveViewRefusals, liveViewRestsUntil) = (0, .now) }
        entries = latest
        reportOrder = report.order
        translated = nil
        if speaks == .steps { followDials(isOther: isOther) }
    }

    private func followDials(isOther: Bool) {
        for (property, order) in [(SonyProperty.shutterSpeed, SonyDial.Order.shutterSpeed), (.aperture, .number), (.iso, .listed), (.exposureCompensation, .number)] {
            guard let entry = entry(property) else { continue }
            var dial = dials[property] ?? SonyDial(order, Self.scale(of: property, entry, model: info.model))
            if order == .listed, !entry.choices.isEmpty {
                let scale = Self.scale(of: property, entry, model: info.model)
                if dial.scale != scale { dial = SonyDial(order, scale) }
            }
            if isOther { dial.forget() }
            dial.saw(entry.value)
            dials[property] = dial
        }
    }

    /// The camera has a list for some dials, and none for others.
    private static func scale(of property: SonyProperty, _ entry: SonyEntry, model: String) -> [Int64] {
        switch property {
        case .shutterSpeed where entry.choices.isEmpty:
            // The smaller bodies stop at 1/4000. The camera itself does not say so.
            let isSmall = ["ILCE-5", "ILCE-6", "ILCE-3", "NEX-"].contains { model.hasPrefix($0) }
            return [SonyValue.bulb] + SonyValue.shutterSpeeds.filter { !isSmall || $0 <= 1 << 16 | 4000 || $0 >= 2 << 16 }
        case .aperture where entry.choices.isEmpty: return SonyValue.apertures
        case .exposureCompensation: return entry.choices.filter { SonyValue.value($0, of: property) != nil }.sorted()
        case .iso where model == "ILCE-5100": return entry.choices.filter { isRealISO($0) }
        default: return entry.choices
        }
    }

    /// An A5100 lists 25 to 80 and more than 25600 as well, which neither its menus have nor its dial reaches.
    private static func isRealISO(_ value: Int64) -> Bool { value & 0xFF_FFFF == 0xFF_FFFF || (100...25600).contains(value & 0xFF_FFFF) }

    /// Hands over the photos that have appeared since the last call.
    public func takePendingObjects() -> [CameraObject] {
        defer { pendingObjects.removeAll() }
        return pendingObjects
    }

    // MARK: Photos

    /// Brings every photo that waits in the camera over here. On an older body that is the only place where it is, and it
    /// is gone when the cable comes out.
    private func fetchPhotos() async throws {
        if let fetching { return try await fetching.value }
        guard waitingPhotos > 0, roomLeft > 0 else { return }
        let task = Task {
            // The number must be fresh each time: asking for a photo that is not there can crash the camera.
            while waitingPhotos > 0, roomLeft > 0 {
                try await fetchOne()
                try await readAgain()
            }
        }
        fetching = task
        defer { fetching = nil }
        // Not cancelled with the caller, because half a photo would be lost.
        try await task.value
    }

    private var waitingPhotos: Int64 {
        let number = value(.photosWaiting) ?? 0
        return number & 0x8000 != 0 ? number & 0x7FFF : 0
    }

    private var roomLeft: Int { Self.roomForPhotos - held.values.reduce(0) { $0 + $1.data.count } }

    private func fetchOne() async throws {
        let began = ContinuousClock.now
        guard let photo = ObjectInfo(try await run(PTPOperation.getObjectInfo, [SonyObject.photo], busyRetries: 100).data) else { throw CameraError.malformedReply }
        let data = try await run(PTPOperation.getObject, [SonyObject.photo], busyRetries: 100).data
        nextHandle += 1
        // The size from its description, so that one that is cut short is noticed when it is stored.
        let size = photo.size == Int(UInt32.max) ? data.count : max(photo.size, data.count)
        let object = CameraObject(handle: nextHandle, format: photo.format, size: size, name: photo.name, isHeldForHost: !isOnCardToo)
        held[object.handle] = (object, data)
        pendingObjects.append(object)
        let seconds = (ContinuousClock.now - began) / .seconds(1)
        fetches = fetches.suffix(7) + ["\(object.fileName) \(data.count) of \(photo.size) bytes in \(Int(seconds * 1000)) ms"]
    }

    /// Whether the camera also writes its photos to the card. An older one does not say, and then it does not.
    var isOnCardToo: Bool { value(.destination) == 0x11 }

    public func download(_ object: CameraObject, turn: @Sendable () async throws -> Void, receive: @Sendable (Data) throws -> Void) async throws {
        guard let photo = held[object.handle], photo.info == object else { throw CameraError.refused(operation: PTPOperation.getObject, response: PTPResponse.invalidObject) }
        try await turn()
        guard photo.data.count >= object.size else {
            if !photo.data.isEmpty { try receive(photo.data) }
            throw CameraError.shortTransfer(expected: object.size, received: photo.data.count)
        }
        try receive(photo.data)
    }

    public func stillHas(_ object: CameraObject) -> Bool { held[object.handle]?.info == object }
    /// Async like the one for all cameras, which would be called in its place otherwise.
    public func isHere(_ object: CameraObject) async -> Bool { stillHas(object) }
    public nonisolated var showsCard: Bool { false }

    public func confirmStored(_ object: CameraObject) { held[object.handle] = nil }

    // MARK: Settings

    /// Gives a setting its value and waits until the camera says so.
    func write(_ property: SonyProperty, _ value: Int64, atMost: Duration = .seconds(3)) async throws {
        guard entry(property) != nil else { throw CameraError.notSupported }
        if isAt(property, value) { return }
        if rests(property) {
            let end = ContinuousClock.now + .seconds(6)
            repeat {
                try await Task.sleep(for: .milliseconds(30))
                try await read()
            } while rests(property) && .now < end
        }
        guard let entry = entry(property), !rests(property) else { throw notTaken(property, value) }
        do {
            try await run(SonyOperation.setProperty, [UInt32(property.rawValue)], payload: entry.data(value), busyRetries: 40)
        } catch CameraError.refused {
            // It can close just now, which only the next report says.
            try await readAgain()
            guard rests(property) else { throw notTaken(property, value) }
            return try await write(property, value, atMost: atMost)
        }
        let end = ContinuousClock.now + atMost
        repeat {
            try await read()
            if isAt(property, value) { return }
            try await Task.sleep(for: .milliseconds(30))
        } while .now < end
    }

    /// An A5100 lists its metering in the newer numbers and then reports the older ones.
    private func isAt(_ property: SonyProperty, _ code: Int64) -> Bool {
        guard let now = value(property) else { return false }
        return now == code || property == .metering && SonyValue.value(now, of: property) == SonyValue.value(code, of: property)
    }

    /// An A5100 closes these for about three seconds after each photo.
    func rests(_ property: SonyProperty) -> Bool {
        speaks == .steps && (property == .compression || property == .aspectRatio) && entry(property)?.state == .off
    }

    func press(_ control: SonyControl, _ value: UInt16, busyRetries: Int = 20) async throws {
        try await run(SonyOperation.control, [UInt32(control.rawValue)], payload: SonyEntry.data(Int64(value), type: 4), busyRetries: busyRetries)
    }

    /// Turns a dial until the camera is at the value. When another value is wanted meanwhile, it goes there instead.
    func turn(_ property: SonyProperty, to target: Int64) async throws {
        targets[property] = target
        if let turning = turning[property] { return try await turning.value }
        let task = Task { try await turnAll(property) }
        turning[property] = task
        defer { turning[property] = nil }
        try await task.value
    }

    private func turnAll(_ property: SonyProperty) async throws {
        guard let control = SonyControl(rawValue: property.rawValue) else { throw CameraError.notSupported }
        defer { targets[property] = nil }
        let end = ContinuousClock.now + .seconds(20)
        var still = 0, isLongWayWorth = true
        try await read()
        while let target = targets[property] {
            guard let from = value(property), let dial = dials[property] else { throw CameraError.notSupported }
            if from == target { return }
            let distance = dial.steps(from: from, to: target)
            guard distance != 0, .now < end else { throw notTaken(property, target) }
            func send(_ steps: Int) async throws {
                let sent = Int8(steps) * (reversed.contains(property) ? -1 : 1)
                try await run(SonyOperation.control, [UInt32(control.rawValue)], payload: Data([UInt8(bitPattern: sent)]), busyRetries: 40)
            }
            // A second try goes by single steps, to learn what the dial has.
            // On an A5100 about half of a long way arrives at once, which is still faster than counting it all.
            let jumps = still == 0 && (info.model == "ILCE-5100" ? isLongWayWorth && abs(distance) > 8 : turns == .jump)
            var steps = jumps ? min(max(distance, -100), 100) : still == 0 ? 0 : distance.signum()
            var wanted = target
            if steps != 0 {
                try await send(steps)
            } else {
                // A real A5100 loses steps that are sent together or less than a quarter of a second apart, and shows them only
                // after 0.8 s. So they are counted here, and a newer wish is followed on the way.
                while let newest = targets[property], case let left = dial.steps(from: from, to: newest) - steps, left != 0, .now < end {
                    wanted = newest
                    if steps != 0 { try await Task.sleep(for: Self.dialPause) }
                    try await send(left.signum())
                    steps += left.signum()
                }
                // It went back to where it was.
                if steps == 0 { try await Task.sleep(for: .milliseconds(1000)); try await read(); continue }
            }
            let to = try await rest(of: property, from: from, wanted: wanted)
            let moved = dials[property]?.steps(from: from, to: to) ?? 0
            turnNotes = turnNotes.suffix(15) + ["\(property) \(steps > 0 ? "+" : "")\(steps): \(String(from, radix: 16)) to \(String(to, radix: 16))"]
            if to == from {
                still += 1
                // Once can be a camera that was busy.
                guard still > 1 else { continue }
                dials[property]?.ended(at: from, goingForward: steps > 0)
                throw notTaken(property, target)
            }
            still = 0
            if moved.signum() == -steps.signum() {
                // Learned once. A second time it is not the direction that is wrong.
                guard reversed.insert(property).inserted else { throw notTaken(property, target) }
                continue
            }
            if abs(steps) == 1 {
                dials[property]?.stepped(from: from, to: to)
            } else if jumps, abs(moved) != abs(steps) {
                // This body loses steps, or its list names values that it does not have.
                turns = .oneByOne
                isLongWayWorth = abs(moved) > 4
            }
        }
    }

    private static let dialPause: Duration = .milliseconds(250)

    /// Where the dial has come to rest. It answers late, and a long way can take it more than one report.
    private func rest(of property: SonyProperty, from: Int64, wanted: Int64) async throws -> Int64 {
        let sent = ContinuousClock.now
        var last = value(property) ?? from, since = sent
        while .now - sent < .milliseconds(1500) {
            let now = value(property) ?? from
            if now == wanted { return now }
            if now != last { (last, since) = (now, .now) }
            // Another step on top of one that is still under way would go too far.
            if now != from, .now - since > .milliseconds(150), .now - sent > .milliseconds(1100) { return now }
            try await Task.sleep(for: .milliseconds(25))
            try await read()
        }
        return last
    }

    private func notTaken(_ property: SonyProperty, _ code: Int64) -> CameraError {
        let setting = Self.settings.first { $0.value.contains(property) }?.key ?? .shutterSpeed
        return .notTaken(setting, SonyValue.value(code, of: property) ?? SettingValue(String(code)))
    }

    // MARK: Live view

    /// It runs by itself for as long as the camera is on PC Remote.
    public func startLiveView() async throws { (liveViewNeedsIntroduction, liveViewRefusals, liveViewRestsUntil) = (true, 0, .now) }
    public func stopLiveView() async {}

    public func liveFrame() async throws -> LiveFrame? {
        // A photo goes first, because it takes the cable for longer than a frame.
        if let fetching { try await fetching.value }
        let operation = liveViewNeedsIntroduction ? PTPOperation.getObjectInfo : PTPOperation.getObject
        // A real A5100 that was asked in Movie mode stopped answering altogether, so it is not asked there. Sony's own webcam
        // program has its owners start in Auto and turn to movies later. Another body is asked once.
        let isMovie = value(.mode).map { SonyValue.movieModes.contains($0 & 0xFFFF) } == true
        if isMovie, !liveViewRuns, liveViewRefusals > 0 || info.model == "ILCE-5100" { throw CameraError.noLiveViewInMovieMode }
        // Until the third refusal it can be passing, as while the camera wakes up.
        func refused() throws -> LiveFrame? {
            guard liveViewRefusals > 2 else { return nil }
            throw CameraError.refused(operation: operation, response: PTPResponse.none)
        }
        guard .now >= liveViewRestsUntil else { return try refused() }
        let reply = try await send(operation, [SonyObject.liveView])
        switch reply.code {
        case PTPResponse.ok: break
        case PTPResponse.none:
            // Each refusal holds up the commands after it, so it is asked less and less often, and in the other way.
            liveViewRefusals += 1
            liveViewRuns = false
            liveViewRestsUntil = .now + .milliseconds(min(250 << min(liveViewRefusals, 5), 4000))
            liveViewNeedsIntroduction.toggle()
            liveViewNote = "\(String(operation, radix: 16)) refused without a word, \(liveViewRefusals) times"
            return try refused()
        case PTPResponse.deviceBusy, PTPResponse.accessDenied, PTPResponse.invalidObject:
            // It is asked faster than it has pictures, or is not ready.
            if operation == PTPOperation.getObject { liveViewNeedsIntroduction = reply.code == PTPResponse.invalidObject }
            return nil
        default: throw CameraError.refused(operation: operation, response: reply.code)
        }
        guard operation == PTPOperation.getObject else {
            liveViewNeedsIntroduction = false
            return try await liveFrame()
        }
        guard let jpeg = SonyLiveView.picture(in: reply.data) else {
            liveViewNote = "unreadable, " + reply.data.prefix(64).map { String(format: "%02x", $0) }.joined(separator: " ")
            return nil
        }
        (liveViewRefusals, liveViewRuns) = (0, true)
        liveViewNote = "\(jpeg.count) bytes after " + reply.data.prefix(32).map { String(format: "%02x", $0) }.joined(separator: " ")
        return LiveFrame(jpeg: jpeg)
    }

    // MARK: Not from the computer

    public func zoom(_ factor: Int, center: CGPoint?) async throws { throw CameraError.notSupported }
    public func zoomLens(_ movement: LensZoom) async throws {
        guard abilities.has(.zoomLens) else { throw CameraError.notSupported }
        lensStop?.cancel()
        let amount: Int8 = switch movement { case .closer: 1; case .wider: -1; case .stop: 0 }
        if movement != .stop {
            isLensZooming = true
            // Whoever started it may be gone. No lens takes longer from one end to the other.
            lensStop = Task {
                guard (try? await Task.sleep(for: .seconds(15))) != nil else { return }
                try? await zoomLens(.stop)
            }
        }
        try await run(SonyOperation.control, [UInt32(SonyControl.zoomLens.rawValue)], payload: Data([UInt8(bitPattern: amount)]), busyRetries: 40)
        if movement == .stop { isLensZooming = false }
    }

    public func previewDepth(_ isOn: Bool) async throws { throw CameraError.notSupported }
    public func requestShutterCount() async throws { throw CameraError.notSupported }
    /// Sony hides its counter in a part of the photo that nobody else can read.
    public nonisolated func shotsTaken(inPhoto data: Data) -> UInt32? { nil }

    // MARK: Focus

    var isManualFocus: Bool { value(.focusMode) == 1 }

    /// Halfway down until the camera says how it went. It stays down.
    private func focusNow(atMost: Duration) async throws -> FocusResult {
        try await press(.halfPress, SonyControl.down, busyRetries: 60)
        guard !isManualFocus else { return .unknown }
        let end = ContinuousClock.now + atMost
        while .now < end {
            try await read()
            switch value(.focusState) {
            case 2, 6: return .focused
            case 3, 7: return .notFocused
            default: try await Task.sleep(for: .milliseconds(15))
            }
        }
        return .unknown
    }

    public func focus(at place: CGPoint) async throws -> FocusResult {
        guard abilities.has(.focusPoint) else { throw CameraError.notSupported }
        await returnFocusMode()
        func part(_ part: Double, _ size: Double) -> UInt32 { UInt32(min(max(part, 0), 1) * (size - 1)) }
        // Only a spot can be moved.
        if let area = entry(.focusArea), !(0x101...0x104).contains(area.value), area.choices.contains(0x102) { try await write(.focusArea, 0x102) }
        try await run(SonyOperation.control, [UInt32(SonyControl.focusPoint.rawValue)],
                      payload: SonyEntry.data(Int64(part(place.x, 640) << 16 | part(place.y, 480)), type: 6), busyRetries: 20)
        do {
            let result = try await focusNow(atMost: .seconds(2))
            await letGo()
            return result
        } catch {
            await letGo()
            throw error
        }
    }

    public func moveFocus(_ step: FocusStep, _ direction: FocusDirection) async throws {
        guard abilities.has(.moveFocus) else { throw CameraError.notSupported }
        // The camera moves the lens only while it does not focus by itself.
        await holdFocus()
        let amount: Int64 = switch step { case .small: 1; case .medium: 3; case .large: 7 }
        try await run(SonyOperation.control, [UInt32(SonyControl.moveFocus.rawValue)],
                      payload: SonyEntry.data(direction == .near ? -amount : amount, type: 3), busyRetries: 40)
        returnFocusModeSoon()
    }

    /// The camera focuses on every half press, unless it is on manual focus. So it goes there for a photo without focusing,
    /// and back when no other one follows.
    private func holdFocus() async {
        focusReturn?.cancel()
        guard let now = value(.focusMode), !isManualFocus, entry(.focusMode)?.choices.contains(1) == true else { return }
        do {
            try await write(.focusMode, 1, atMost: .milliseconds(1500))
            if isManualFocus { focusModeBefore = focusModeBefore ?? now }
        } catch {}
    }

    private func returnFocusModeSoon() {
        guard focusModeBefore != nil else { return }
        focusReturn?.cancel()
        focusReturn = Task {
            guard (try? await Task.sleep(for: .seconds(4))) != nil, !isPressed else { return }
            await returnFocusMode()
        }
    }

    private func returnFocusMode() async {
        guard let mode = focusModeBefore else { return }
        focusModeBefore = nil
        // Someone may have changed it on the camera meanwhile.
        if isManualFocus { try? await write(.focusMode, mode, atMost: .milliseconds(1500)) }
    }

    // MARK: Shooting

    public func takePhoto(autofocus: Bool) async throws {
        try await holdShutter(autofocus: autofocus)
        // Too short a press can go unnoticed.
        try? await Task.sleep(for: .milliseconds(40))
        await letGo()
        if !autofocus { returnFocusModeSoon() }
    }

    public func holdShutter(autofocus: Bool) async throws {
        // The first photo of a newer body fails for up to three seconds after connecting.
        if speaks == .values, .now - openedAt < .seconds(3) { try await Task.sleep(until: openedAt + .seconds(3), clock: .continuous) }
        focusReturn?.cancel()
        if autofocus { await returnFocusMode() } else { await holdFocus() }
        let began = ContinuousClock.now
        func after() -> String { "after \(Int((ContinuousClock.now - began) / .milliseconds(1))) ms" }
        isPressed = true
        do {
            let result = try await focusNow(atMost: .milliseconds(2500))
            lastShot = "\(autofocus ? "with" : "without") autofocus, focus \(result) \(after())"
            // Pressed on, the camera would wait for focus, and fire at some time nobody expects.
            if result == .notFocused, autofocus { throw CameraError.notFocused }
            try await press(.fullPress, SonyControl.down, busyRetries: 40)
            lastShot += ", pressed \(after())"
            expectPhoto()
        } catch {
            lastShot += ", failed \(after())"
            await letGo()
            throw error
        }
    }

    private func expectPhoto() { busyUntil = .now + .seconds(5) }

    /// Not cancelled with the caller: a held shutter would keep the camera firing.
    public func letGo() async {
        await Task {
            for button in [SonyControl.fullPress, .halfPress] { try? await press(button, SonyControl.up, busyRetries: 100) }
        }.value
        isPressed = false
    }

    /// The camera must be on Bulb, which on a Sony is the longest shutter speed in M.
    public func startBulb() async throws {
        guard status.values[.mode]?.name == "Bulb", abilities.has(.oneShot) else { throw CameraError.notSupported }
        isBulbOpen = true
        do {
            try await press(.halfPress, SonyControl.up)
            try await press(.oneShot, SonyControl.down, busyRetries: 40)
        } catch {
            // Without an answer it may have started all the same.
            if !CameraError.isLinkLost(error) { isBulbOpen = false }
            throw error
        }
    }

    public func endBulb() async throws {
        guard isBulbOpen else { return }
        // Tries for a while, because the shutter would stay open.
        for button in [SonyControl.fullPress, .halfPress, .oneShot] { try await press(button, SonyControl.up, busyRetries: 200) }
        isBulbOpen = false
        expectPhoto()
    }

    // MARK: Movies

    public func startMovie() async throws { try await record(true) }

    /// Not cancelled with the caller, because the camera would go on recording.
    public func stopMovie() async throws { try await Task { try await record(false) }.value }

    /// Some bodies record for as long as the button is held, others start and stop with each press. Both come right here,
    /// because the camera says whether it records.
    private func record(_ isOn: Bool) async throws {
        guard abilities.has(.recordMovie) else { throw CameraError.notSupported }
        try await read()
        if status.isRecording == isOn { return }
        for button in isOn ? [SonyControl.down] : [SonyControl.up, SonyControl.down] {
            try await press(.recordMovie, button, busyRetries: 40)
            for _ in 0..<50 {
                try await read()
                guard status.isRecording == isOn else {
                    try await Task.sleep(for: .milliseconds(30))
                    continue
                }
                if !isOn, button == SonyControl.down { try await press(.recordMovie, SonyControl.up, busyRetries: 40) }
                return
            }
        }
        try? await press(.recordMovie, SonyControl.up)
        throw CameraError.recordingNotTaken(isOn)
    }

    // MARK: Transactions

    @discardableResult
    func run(_ operation: UInt16, _ parameters: [UInt32] = [], payload: Data? = nil, busyRetries: Int = 0) async throws -> PTPReply {
        var retries = busyRetries, again = Self.isHarmlessTwice(operation, parameters) ? 3 : 0
        while true {
            let reply = try await send(operation, parameters, payload)
            switch reply.code {
            case PTPResponse.ok: return reply
            case PTPResponse.deviceBusy where retries > 0: retries -= 1
            case PTPResponse.none where again > 0: again -= 1
            default: throw CameraError.refused(operation: operation, response: reply.code)
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    /// Without an answer nobody knows whether the camera did it. Asking or setting a value again does no harm, but a dial
    /// would turn twice, and a photo that was fetched is gone.
    private static func isHarmlessTwice(_ operation: UInt16, _ parameters: [UInt32]) -> Bool {
        operation != SonyOperation.control && !(operation == PTPOperation.getObject && parameters == [SonyObject.photo])
    }

    /// Every command goes through here. An A5100 can refuse one without a reply, by stalling the cable. macOS then hands
    /// over nothing, and loses the next command too, before the camera has heard it.
    private func send(_ operation: UInt16, _ parameters: [UInt32], _ payload: Data? = nil) async throws -> PTPReply {
        for _ in 0..<5 {
            await clearing?.value
            let stallsBefore = stalls
            do {
                return try await transport.send(operation, parameters, payload: payload)
            } catch CameraError.malformedReply {
                let wasFirst = stalls == stallsBefore
                stalls += 1
                if wasFirst {
                    try await clear()
                    return PTPReply(code: PTPResponse.none)
                }
                // This one was only in line behind the one that was refused, and never got to the camera.
            }
        }
        throw CameraError.malformedReply
    }

    /// Asks for something harmless until there is an answer again.
    private func clear() async throws {
        let task = Task {
            for _ in 0..<4 {
                if let reply = try? await transport.send(PTPOperation.getDeviceInfo, [], payload: nil), reply.code == PTPResponse.ok { return true }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return false
        }
        clearing = Task { _ = await task.value }
        let isClear = await task.value
        clearing = nil
        if !isClear { throw CameraError.malformedReply }
    }
}

enum SonyLiveView {
    /// The picture begins where the first number says. Its bytes can look like a JPEG before that too.
    static func picture(in data: Data) -> Data? {
        let reader = ByteReader(data)
        guard let place = reader.u32(0).map(Int.init), let mark = reader.bytes(place, 2), mark.elementsEqual([0xFF, 0xD8]),
              var jpeg = reader.bytes(place, data.count - place) else { return nil }
        // The second number is its length. What follows is padding or a description.
        if let length = reader.u32(4).map(Int.init), length > 2, length < jpeg.count, let whole = reader.bytes(place, length),
           whole.suffix(2).elementsEqual([0xFF, 0xD9]) { jpeg = whole }
        return Data(jpeg)
    }
}
