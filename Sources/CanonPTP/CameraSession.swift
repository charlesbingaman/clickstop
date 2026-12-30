import Cameras
import Foundation

/// What the camera has said about itself, in its own codes.
struct CanonState: Sendable, Equatable {
    var values: [CanonProperty: UInt32] = [:]
    var choices: [CanonProperty: [UInt32]] = [:]
    var shutterCount: ShutterCount?
    /// What the camera would use for a photo now, by its meter.
    var readings: [CanonProperty: CanonDisplay.Reading] = [:]
}

/// Where the camera puts a new photo.
public enum CaptureDestination: Sendable {
    /// On the memory card. The photo stays there after it is copied.
    case card
    /// In the camera's memory only, until the computer has it.
    case computer
}

/// Remote control of one Canon EOS camera.
///
/// Every operation is its own transaction, so live view, event polling, downloads
/// and the shutter can all be driven from separate tasks and take turns on the cable.
public actor CameraSession: RemoteCamera {
    /// Larger reads are reported to upset recent EOS bodies.
    static let chunkSize = 1 << 20

    let transport: any PTPTransport
    private(set) var state = CanonState() { didSet { translated = nil } }
    private(set) var info = DeviceInfo() { didSet { translated = nil } }
    /// `state` in plain words. It is asked for many times a second and seldom changes.
    var translated: CameraStatus?
    private var pendingObjects: [CameraObject] = []
    /// The newest files the camera announced, to know one that it announces again.
    private(set) var announced: [CameraObject] = []
    /// Other announcements of the same files, for the timing report too.
    private(set) var repeats: [CameraObject] = []
    /// What the camera was set to before this app changed it.
    struct Originals: Sendable, Equatable {
        var output: UInt32?
        var destination: UInt32?
    }
    private(set) var originals = Originals()
    private var previous: CameraSession?
    private var isOpen = false
    private var isZoomed = false
    private var isDepthShown = false
    private var isInMovieMode = false
    /// Whether the computer has taken the place of the mode dial.
    var isDialOverruled = false
    /// An EOS M is led in another way than all other EOS cameras.
    private(set) var isCompact = false
    /// Whether the shutter button is held, and whether it is held halfway only to wake the meter.
    private var isPressed = false, isFocusing = false
    private var measuring: Task<Void, Never>?
    /// When the meter was woken and what the camera said, for the report.
    private(set) var measures: [String] = []
    /// While a long exposure runs, how its shutter is held open.
    private(set) var bulb: Bulb?
    enum Bulb { case byCommand, byButton }
    private var focusFrames: [FocusFrame] = []
    public private(set) var isShuttingDown = false
    /// What the camera answered to the last press of the shutter, for the timing report.
    private(set) var lastShot = ""
    /// The last report of the camera's displays as it came, for the timing report.
    private(set) var lastDisplay = Data()
    /// The latest of these reports that differed from the one before, with the time since the camera was opened.
    private(set) var displays: [(time: Duration, body: Data)] = []
    private let start = ContinuousClock.now
    /// The latest live view reply as it came, for the timing report.
    private(set) var lastLiveView = Data()
    /// What it has said about how the camera is held.
    private(set) var levels = LevelLog()
    /// How long each part of `open()` took, for the timing report.
    private(set) var openSteps: [(name: String, duration: Duration)] = []

    /// - Parameter previous: the lost session that this one follows. The camera may still have
    ///   the settings that were changed then.
    public init(transport: any PTPTransport, following previous: CameraSession? = nil) {
        self.transport = transport
        self.previous = previous
    }

    // MARK: Connection

    public func open() async throws {
        var leftOpen: Bulb?
        if let previous { (originals, leftOpen) = await (previous.originals, previous.bulb) }
        previous = nil
        var mark = ContinuousClock.now
        func finish(_ step: String) {
            openSteps.append((step, ContinuousClock.now - mark))
            mark = .now
        }
        var refusal: CameraError?
        do {
            try await run(CanonOperation.setRemoteMode, [1])
        } catch CameraError.refused where transport.isWireless {
            // Some newer bodies want this one over a network.
            try await run(CanonOperation.setRemoteMode, [5])
        } catch let error as CameraError {
            // An EOS M may want another one, which is known only once it has told its name.
            guard case .refused = error else { throw error }
            refusal = error
        }
        isOpen = refusal == nil
        // The connection was lost during a long exposure, and the shutter may still be open.
        if let leftOpen {
            bulb = leftOpen
            try? await endBulb()
            bulb = nil
        }
        finish("take control")
        // Without this the camera still works, and is only asked for less.
        info = (try? await run(PTPOperation.getDeviceInfo).data).flatMap(DeviceInfo.init) ?? DeviceInfo()
        finish("read abilities")
        isCompact = CameraModel.isCompact(info.model)
        if isCompact {
            try await takeCompact()
            isOpen = true
            finish("take control of an EOS M")
        } else if let refusal {
            throw refusal
        }
        guard info.operations.isEmpty || info.operations.contains(CanonOperation.releaseOn) || isOld else {
            await close()
            throw CameraError.notControllable
        }
        try await run(CanonOperation.setEventMode, [1])
        finish("turn on events")
        // The camera describes all its settings in the first events, sometimes a moment late.
        var attempts = 0
        while attempts < 20 {
            attempts += 1
            try await pollEvents()
            if state.values[.liveViewOutput] != nil && state.values[.shutterSpeed] != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        finish("read settings (\(attempts) tries)")
        // Without this the camera never says which shutter speed, aperture or ISO it has chosen itself.
        if info.operations.contains(CanonOperation.reportDisplay) {
            _ = try? await run(CanonOperation.reportDisplay, [CanonDisplay.wanted], busyRetries: 5)
            try await pollEvents()
            finish("turn on the meter")
        }
        if isCompact, usesOwnLiveView {
            // They are said to need this before they send a live view.
            try await run(CanonOperation.setEventMode, [2])
            try await set(.liveViewOutput, to: Self.compactOutput)
            state.values[.liveViewOutput] = Self.compactOutput
            try await Task.sleep(for: .seconds(1))
            try await pollEvents()
            finish("turn on the live view of an EOS M")
        }
    }

    /// What an EOS M wants in place of 1. Some can do more once they are in it, so they are asked again.
    private func takeCompact() async throws {
        if CameraModel.canon(info.model)?.name != "EOS M6 Mark II" { try await run(CanonOperation.setRemoteMode, [0x15]) }
        if let new = (try? await run(PTPOperation.getDeviceInfo).data).flatMap(DeviceInfo.init) { info = new }
    }

    /// The live view of an EOS M goes to a place of its own. The last two of them behave like an EOS R there.
    private var usesOwnLiveView: Bool { !["EOS M6 Mark II", "EOS M50 Mark II"].contains(CameraModel.canon(info.model)?.name) }
    private static let compactOutput: UInt32 = 8

    /// Whether it has only the one command of old bodies for taking a photo.
    private var isOld: Bool { !info.operations.contains(CanonOperation.releaseOn) && info.operations.contains(CanonOperation.release) }

    /// Puts back what was changed and returns control to the camera body.
    public func close() async {
        guard isOpen else { return await transport.end() }
        isOpen = false
        if bulb != nil { try? await endBulb() }
        if isInMovieMode { try? await stopMovie() }
        await stopLiveView()
        if levels.isAsked { _ = try? await run(CanonOperation.reportLevel, [0]) }
        if isDialOverruled { _ = try? await run(CanonOperation.overruleDial, [0], busyRetries: 5) }
        isDialOverruled = false
        if isCompact, state.values[.liveViewOutput] == Self.compactOutput { try? await set(.liveViewOutput, to: 0) }
        if let destination = originals.destination {
            try? await set(.captureDestination, to: destination)
        }
        try? await pollEvents()
        if transport.isWireless {
            // Over a network the steps below can leave the camera's own screen dark.
            try? await set(.liveViewOutput, to: 1)
            return await transport.end()
        }
        for (operation, mode) in [(CanonOperation.setRemoteMode, UInt32(0)),
                                  (CanonOperation.setRemoteMode, 1),
                                  (CanonOperation.setEventMode, 0)] {
            _ = try? await run(operation, [mode])
        }
        await transport.end()
    }

    /// Not every body has this operation, so a refusal is not a fault.
    public func keepAwake() async throws {
        do { try await run(CanonOperation.keepDeviceOn) } catch CameraError.refused {}
    }

    // MARK: Events

    /// Reads everything the camera has to report and updates `state`.
    public func pollEvents() async throws {
        // A camera that never runs dry must not hold the caller here.
        for _ in 0..<50 {
            let events = CanonEvent.parse(try await run(CanonOperation.getEvents).data)
            events.forEach(apply)
            // The meter can change all the time, so its reports alone are no reason to ask again.
            if events.allSatisfy({ if case .displayChanged = $0 { true } else { false } }) { return }
        }
    }

    /// Hands over the photos that have appeared since the last call.
    public func takePendingObjects() -> [CameraObject] {
        defer { pendingObjects.removeAll() }
        return pendingObjects
    }

    private func apply(_ event: CanonEvent) {
        switch event {
        case .propertyChanged(let id, let data):
            if let count = ShutterCount(property: id, value: data) { state.shutterCount = count }
            guard let property = CanonProperty(rawValue: id) else { return }
            let reader = ByteReader(data)
            var start = 0
            let value = property == .quality ? ImageQuality(reader, at: &start)?.code
                : property.valueSize == 4 ? reader.u32(0) : reader.u16(0).map(UInt32.init)
            if let value { state.values[property] = value }
            if property == .displayVersion { readDisplay() }
        case .choicesChanged(let id, let choices):
            guard let property = CanonProperty(rawValue: id) else { return }
            state.choices[property] = choices
        case .objectReady(let object):
            // A camera that writes to both of its cards announces each photo twice, under two handles.
            if announced.contains(where: { $0.isSameFile(as: object) }) {
                repeats = repeats.suffix(99) + [object]
            } else {
                announced = announced.suffix(499) + [object]
                pendingObjects.append(object)
            }
        case .displayChanged(let body):
            if body != lastDisplay { displays = displays.suffix(23) + [(ContinuousClock.now - start, body)] }
            lastDisplay = body
            readDisplay()
        case .shuttingDown:
            isShuttingDown = true
        case .other:
            break
        }
    }

    private func readDisplay() {
        guard let version = state.values[.displayVersion], !lastDisplay.isEmpty else { return }
        state.readings.merge(CanonDisplay.read(lastDisplay, version: version)) { $1 }
    }

    // MARK: Settings

    func set(_ property: CanonProperty, to value: UInt32) async throws {
        var body = Data()
        if property == .quality { body = ImageQuality(code: value).data } else { body.append(le: value) }
        var payload = Data()
        payload.append(le: UInt32(8 + body.count))
        payload.append(le: property.rawValue)
        payload.append(body)
        try await run(CanonOperation.setProperty, payload: payload, busyRetries: 20)
    }

    private static let hostMemory: UInt32 = 4

    public func setDestination(_ destination: CaptureDestination) async throws {
        guard let current = state.values[.captureDestination] else { return }
        if originals.destination == nil { originals.destination = current }
        switch destination {
        case .computer:
            try await set(.captureDestination, to: Self.hostMemory)
            // The camera only shoots to the computer if it believes there is room.
            try await run(CanonOperation.hostCapacity, [0x0FFF_FFFF, 0x1000, 1], busyRetries: 20)
        case .card:
            let card = originals.destination == Self.hostMemory ? 2 : (originals.destination ?? 2)
            try await set(.captureDestination, to: card)
        }
        try await pollEvents()
    }

    public func keepOnCard() async throws {
        // Left as it is where a card is part of it: some bodies have one value for each of their cards.
        if state.values[.captureDestination] == Self.hostMemory { try await setDestination(.card) }
    }

    /// Asks a mirrorless EOS R body for its shutter count, if it did not offer it when
    /// connecting. Do not use this on other bodies, and never ask for the exact counter:
    /// a camera that lacks it can hang until it is switched off and on.
    public func requestShutterCount() async throws {
        try await run(CanonOperation.requestProperty, [ShutterCount.roundedProperty], busyRetries: 5)
        for _ in 0..<10 where state.shutterCount == nil {
            try await pollEvents()
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: Live view

    public func startLiveView() async throws {
        if state.values[.liveViewMode] == 0 {
            try await set(.liveViewMode, to: 1)
        }
        let output = state.values[.liveViewOutput] ?? 0
        if output & ~1 == 0 {
            originals.output = output
            try await set(.liveViewOutput, to: 2)
            state.values[.liveViewOutput] = 2
        }
    }

    public func zoom(_ factor: Int, center: CGPoint?) async throws {
        if let center, let sensor, factor > 1 {
            let part = 1 / Double(factor)
            func edge(_ place: Double, _ size: Double) -> UInt32 { UInt32(min(max(place - part / 2, 0), 1 - part) * size) }
            // Older bodies choose the place themselves.
            do {
                try await run(CanonOperation.zoomPosition, [edge(center.x, sensor.width), edge(center.y, sensor.height)], busyRetries: 5)
            } catch CameraError.refused {}
        }
        try await run(CanonOperation.zoom, [UInt32(factor)], busyRetries: 5)
        isZoomed = factor > 1
    }

    /// An R5 has a property for it. Others may have only the operation.
    public func previewDepth(_ isOn: Bool) async throws {
        if state.values[.depthPreview] != nil {
            try await set(.depthPreview, to: isOn ? 1 : 0)
        } else {
            guard info.operations.contains(CanonOperation.depthPreview) else { throw CameraError.notSupported }
            try await run(CanonOperation.depthPreview, [isOn ? 1 : 0], busyRetries: 20)
        }
        isDepthShown = isOn
    }

    public func stopLiveView() async {
        if isDepthShown { try? await previewDepth(false) }
        if isZoomed { try? await zoom(1, center: nil) }
        guard let output = originals.output else { return }
        originals.output = nil
        try? await set(.liveViewOutput, to: output)
        // The camera reports this a moment later, and live view can be wanted back before that.
        state.values[.liveViewOutput] = output
    }

    public func liveFrame() async throws -> LiveFrame? {
        let reply = try await transport.send(CanonOperation.getLiveView, [0x0020_0000, 0, 0], payload: nil)
        switch reply.code {
        case PTPResponse.ok:
            lastLiveView = reply.data
            let frame = LiveView.frame(in: reply.data, sensor: sensor)
            focusFrames = frame?.focus ?? []
            if frame != nil, levels.add(reply.data, at: ContinuousClock.now - start) { await askForLevel() }
            return frame
        case PTPResponse.deviceBusy, PTPResponse.canonNotReady: return nil
        default: throw CameraError.refused(operation: CanonOperation.getLiveView, response: reply.code)
        }
    }

    /// An R6 Mark III sends it without being asked. Others may not, and older ones may stop when live view starts again.
    private func askForLevel() async {
        guard info.operations.contains(CanonOperation.reportLevel) else { return levels.answer = "not offered" }
        do {
            try await run(CanonOperation.reportLevel, [1], busyRetries: 2)
            (levels.isAsked, levels.answer) = (true, "taken")
        } catch {
            levels.answer = "refused, \(error.localizedDescription)"
        }
    }

    // MARK: Focus

    public func focus(at place: CGPoint) async throws -> FocusResult {
        guard let sensor else { throw CameraError.notSupported }
        isFocusing = true
        defer { isFocusing = false }
        await measuring?.value
        func pixel(_ part: Double, _ size: Double) -> UInt32 { UInt32(min(max(part, 0), 1) * (size - 1)) }
        let x = pixel(place.x, sensor.width), y = pixel(place.y, sensor.height)
        if info.operations.contains(CanonOperation.focusPoint) {
            try await run(CanonOperation.focusPoint, [3, x, y], busyRetries: 20)
        } else {
            try await run(CanonOperation.zoomPosition, [x, y], busyRetries: 20)
        }
        focusFrames = []
        var sawFrames = false
        do {
            try await run(CanonOperation.focus, busyRetries: 20)
            // Live view runs on meanwhile and brings the answer.
            for _ in 0..<40 {
                if focusFrames.contains(where: { [.focused, .tracking].contains($0.state) }) {
                    try await endFocus()
                    return .focused
                }
                sawFrames = sawFrames || !focusFrames.isEmpty
                try await Task.sleep(for: .milliseconds(50))
            }
        } catch {
            try? await endFocus()
            throw error
        }
        try await endFocus()
        return sawFrames ? .notFocused : .unknown
    }

    private func endFocus() async throws {
        do { try await run(CanonOperation.endFocus, busyRetries: 5) } catch CameraError.refused {}
    }

    public func moveFocus(_ step: FocusStep, _ direction: FocusDirection) async throws {
        let amount: UInt32 = switch step { case .small: 1; case .medium: 2; case .large: 3 }
        try await run(CanonOperation.moveFocus, [direction == .near ? amount : 0x8000 | amount], busyRetries: 40)
    }

    // MARK: The meter

    /// The half press without focusing, as with a finger. The camera says what it has chosen only while its meter is awake,
    /// which lasts some seconds. It takes no photo, and gives way to everything else that uses the button.
    public func measureLight() async {
        guard isOpen, !isCompact, !isOld, measuring == nil, !isPressed, !isFocusing, bulb == nil, !isInMovieMode else { return }
        // Not cancelled with the caller, so that the button always comes up again.
        let press = Task {
            var answer = "taken"
            do {
                try await run(CanonOperation.releaseOn, [1, 1], busyRetries: 4)
                try? await Task.sleep(for: .milliseconds(30))
            } catch CameraError.refused(_, let response) {
                answer = "refused with 0x" + String(response, radix: 16, uppercase: true)
            } catch {
                answer = "failed"
            }
            for _ in 0..<5 {
                guard let reply = try? await transport.send(CanonOperation.releaseOff, [1], payload: nil), reply.code == PTPResponse.deviceBusy else { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
            measures = measures.suffix(7) + [String(format: "%.2f s ", (ContinuousClock.now - start) / .seconds(1)) + answer]
        }
        measuring = press
        await press.value
        measuring = nil
    }

    // MARK: Shooting

    /// Focuses if asked, then takes one photo. The button is always let go again.
    public func takePhoto(autofocus: Bool) async throws {
        try await holdShutter(autofocus: autofocus)
        await letGo()
    }

    /// The half press answers only once focusing has ended, so nothing waits in between.
    public func holdShutter(autofocus: Bool) async throws {
        isPressed = true
        await measuring?.value
        lastShot = autofocus ? "with autofocus" : "without autofocus"
        do {
            if isOld { return try await release() }
            // An EOS M takes both halves at once, and always focuses.
            if isCompact { return try await press("whole", [Self.bothHalves, 0], busyRetries: 60) }
            // Right after a setting, a photo or live view starting, the camera can need a moment.
            try await press("half", [1, autofocus ? 0 : 1], busyRetries: 60)
            try await press("full", [2, autofocus ? 0 : 1], busyRetries: 20)
        } catch {
            await letGo()
            guard error as? CameraError == .refused(operation: CanonOperation.releaseOn, response: PTPResponse.deviceBusy),
                  autofocus, state.values[.focusMode] != 3 else { throw error }
            throw CameraError.notFocused
        }
    }

    private static let bothHalves: UInt32 = 3

    /// Takes one photo with the command of old bodies, which answers with a number of its own.
    private func release() async throws {
        let answer = try await run(CanonOperation.release, busyRetries: 60).parameters.first ?? 0
        lastShot += ", released with answer \(answer)"
        switch answer {
        case 0: return
        case 1: throw CameraError.notFocused
        // The card is full, or locked.
        case 7: throw CameraError.refused(operation: CanonOperation.release, response: 0x200C)
        case 8: throw CameraError.refused(operation: CanonOperation.release, response: 0x200D)
        default: throw CameraError.refused(operation: CanonOperation.release, response: 0x2002)
        }
    }

    /// An EOS R5 has no command for long exposures. On B, its shutter is open for as long as the button is held.
    public func startBulb() async throws {
        if info.operations.contains(CanonOperation.startBulb) {
            bulb = .byCommand
            do { try await run(CanonOperation.startBulb, busyRetries: 40) } catch {
                // Without an answer it may have started all the same.
                if CameraError.isLinkLost(error) { try? await endBulb() } else { bulb = nil }
                throw error
            }
        } else {
            // In any other mode, holding the button would take one photo after the other.
            guard state.values[.exposureMode] == 4 else { throw CameraError.notSupported }
            bulb = .byButton
            do { try await holdShutter(autofocus: false) } catch {
                // The button is up again, unless nothing arrived.
                if !CameraError.isLinkLost(error) { bulb = nil }
                throw error
            }
        }
    }

    /// Tries for a while, because the shutter would stay open.
    public func endBulb() async throws {
        switch bulb {
        case nil: return
        case .byCommand: try await run(CanonOperation.endBulb, busyRetries: 200)
        case .byButton:
            try await run(CanonOperation.releaseOff, [2], busyRetries: 200)
            await letGo()
        }
        bulb = nil
    }

    // MARK: Movies

    public func startMovie() async throws {
        try await run(CanonOperation.movieModeOn, busyRetries: 20)
        isInMovieMode = true
        do {
            // The camera needs a moment to change over.
            for attempt in 1... {
                do {
                    try await set(.recording, to: 4)
                    break
                } catch CameraError.refused where attempt < 10 {
                    try await Task.sleep(for: .milliseconds(200))
                }
            }
            state.values[.recording] = 4
        } catch {
            try? await stopMovie()
            throw error
        }
    }

    /// Not cancelled with the caller, because the camera would go on recording.
    public func stopMovie() async throws {
        try await Task {
            if state.values[.recording] == 4 { try await set(.recording, to: 0) }
            state.values[.recording] = 0
            if isInMovieMode { try await run(CanonOperation.movieModeOff, busyRetries: 100) }
            isInMovieMode = false
        }.value
    }

    private func press(_ name: String, _ parameters: [UInt32], busyRetries: Int) async throws {
        let began = ContinuousClock.now
        var result = "failed"
        defer { lastShot += ", \(name) press \(result) after \(Int((ContinuousClock.now - began) / .milliseconds(1))) ms" }
        do {
            try await run(CanonOperation.releaseOn, parameters, busyRetries: busyRetries)
            result = "taken"
        } catch CameraError.refused(let operation, let response) {
            result = "refused with 0x" + String(response, radix: 16, uppercase: true)
            throw CameraError.refused(operation: operation, response: response)
        }
    }

    public func letGo() async {
        // Not cancelled with the caller: a held shutter would keep the camera firing.
        let buttons = isOld ? [] : isCompact ? [Self.bothHalves] : [2, 1]
        await Task { [transport] in
            for button in buttons {
                for _ in 0..<5 {
                    let reply = try? await transport.send(CanonOperation.releaseOff, [button], payload: nil)
                    guard reply?.code == PTPResponse.deviceBusy else { break }
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
        }.value
        isPressed = false
    }

    // MARK: Downloads

    /// Reads a photo from the camera in order, passing each part on as it arrives.
    public func download(_ object: CameraObject, turn: @Sendable () async throws -> Void, receive: @Sendable (Data) throws -> Void) async throws {
        var offset = 0
        while offset < object.size {
            try await turn()
            // Live view and the shutter wait for each part, and a network takes longer for it than a cable.
            let length = min(transport.isWireless ? Self.chunkSize / 2 : Self.chunkSize, object.size - offset)
            let reply = try await run(CanonOperation.getPartialObject,
                                      [object.handle, UInt32(offset), UInt32(length)], busyRetries: 20)
            guard !reply.data.isEmpty, reply.data.count <= length else {
                throw CameraError.shortTransfer(expected: object.size, received: offset)
            }
            try receive(reply.data)
            offset += reply.data.count
        }
    }

    /// Whether the camera still knows this photo by the same handle. After a new connection a
    /// handle could mean another photo, so the name and size must match before it is copied.
    public func stillHas(_ object: CameraObject) async throws -> Bool {
        let info: ByteReader
        do {
            info = ByteReader(try await run(PTPOperation.getObjectInfo, [object.handle], busyRetries: 20).data)
        } catch CameraError.refused {
            return false
        }
        // The size field has 32 bits and is full for anything larger.
        return info.u32(8) == UInt32(clamping: object.size) && info.ptpString(52) == object.name
    }

    /// Tells the camera that a photo held in its memory is safely stored.
    public func confirmStored(_ object: CameraObject) async throws {
        for copy in [object] + repeats where copy.isHeldForHost && (copy.handle == object.handle || copy.isSameFile(as: object)) {
            try await run(CanonOperation.transferComplete, [copy.handle])
        }
        repeats.removeAll { $0.isHeldForHost && $0.isSameFile(as: object) }
    }

    // MARK: Transactions

    @discardableResult
    func run(_ operation: UInt16, _ parameters: [UInt32] = [], payload: Data? = nil,
                     busyRetries: Int = 0) async throws -> PTPReply {
        var retries = busyRetries
        while true {
            let reply = try await transport.send(operation, parameters, payload: payload)
            if reply.code == PTPResponse.ok { return reply }
            guard reply.code == PTPResponse.deviceBusy, retries > 0 else {
                throw CameraError.refused(operation: operation, response: reply.code)
            }
            retries -= 1
            try await Task.sleep(for: .milliseconds(25))
        }
    }
}
