import CanonPTP
import Foundation

/// Stands in for a camera so the app and its tests run without one. It imitates
/// the documented protocol, not the timing or quirks of a real body.
public actor SimulatedCamera: PTPTransport {
    public struct Call: Sendable, Equatable {
        public let operation: UInt16
        public let parameters: [UInt32]

        public init(operation: UInt16, parameters: [UInt32]) {
            self.operation = operation
            self.parameters = parameters
        }
    }

    private static let shutterSpeeds: [UInt32] = [0x68, 0x6B, 0x6D, 0x70, 0x73, 0x75, 0x78, 0x7B, 0x7D, 0x80]
    private static let apertures: [UInt32] = [0x20, 0x23, 0x25, 0x28, 0x2B, 0x2D, 0x30, 0x33, 0x35, 0x38]

    public private(set) var calls: [Call] = []
    public private(set) var values: [CanonProperty: UInt32] = [
        .shutterSpeed: 0x70, .aperture: 0x30, .iso: 0x48, .exposureCompensation: 0, .exposureMode: 3, .whiteBalance: 0,
        .availableShots: 999, .captureDestination: 2, .liveViewOutput: 0, .liveViewMode: 1,
        .drive: 0, .metering: 3, .pictureStyle: 0x81, .kelvin: 5200, .focusMode: 0, .focusArea: 1, .battery: 2, .quality: 0x8003, .displayVersion: 0x13,
        .colorSpace: 1, .aspectRatio: 0, .noiseReduction: 2, .autoLighting: 0x10303, .shutterType: 0, .silentShutter: 0,
        .continuousFocus: 0, .reviewTime: 2, .autoPowerOff: 60, .depthPreview: 0,
    ]
    /// Where the lens is focused, in small steps from the nearest point. Large steps are ten small ones.
    public private(set) var lens = 100
    /// As fractions of the picture.
    public private(set) var focusPoint = CGPoint(x: 0.5, y: 0.5)
    public private(set) var zoomFactor = 1
    public private(set) var zoomCorner = CGPoint.zero
    private var focusState: UInt32 = 0
    private var reportsDisplay = false
    /// What was set by hand before Fv, while it is on.
    private var beforeFv: [CanonProperty: UInt32]?
    /// Whether each photo goes to both cards, and is announced for both.
    private var usesBothCards = false
    /// Shutter speed, aperture and ISO by the meter, in the camera's codes.
    private var metered: [UInt32] = []
    /// While it rests, the display report keeps the old values.
    private var isMeterAwake = true
    private var bulbBegan: ContinuousClock.Instant?
    /// How long the last bulb photo was open.
    public private(set) var lastBulb: Duration?
    /// Whether the picture can be made sharp. Off, focusing fails as in the dark.
    public var canFocus = true
    /// How it is held: roll and pitch in degrees. Nil if it does not say.
    public private(set) var level: (roll: Double, pitch: Double)? = (0, 0)
    /// Whether it says so only after it was asked.
    private var levelWaits = false
    private static let sensor = CGSize(width: 8192, height: 5464)
    /// An EOS R5 has none, and holds the shutter open while the button is held on B.
    private let hasBulbCommand: Bool
    /// As the camera names itself. An EOS M and old bodies behave as others have written down.
    private let model: String
    private var support: CameraModel.Support { CameraModel.canon(model)?.support ?? .untried }
    /// Whether its mode dial can be overruled, and whether the computer does so now.
    private let hasModeDial: Bool
    public private(set) var isDialOverruled = false
    /// The answer of an old body to the command for one photo.
    public var releaseAnswer: UInt32 = 0
    private static let operations: [UInt16] = [
        PTPOperation.getDeviceInfo, PTPOperation.getObjectInfo, CanonOperation.releaseOn, CanonOperation.startBulb, CanonOperation.endBulb,
        CanonOperation.focus, CanonOperation.moveFocus, CanonOperation.zoom, CanonOperation.zoomPosition, CanonOperation.focusPoint,
        CanonOperation.endFocus, CanonOperation.movieModeOn, CanonOperation.movieModeOff, CanonOperation.reportDisplay,
        CanonOperation.reportLevel,
    ]
    public private(set) var photo: Data
    public private(set) var remoteMode: UInt32 = 0

    /// How the camera was set for each photo.
    public private(set) var exposures: [(values: [CanonProperty: UInt32], lens: Int, time: ContinuousClock.Instant)] = []
    public var isBulbOpen: Bool { bulbBegan != nil }

    private var failures: [UInt16: [UInt16]] = [:]
    private var isUnplugged = false
    private var names: [UInt32: String] = [:]
    /// What the last photos show. The next one can look different while they are still being copied.
    private var pictures: [(handle: UInt32, data: Data)] = []
    private var queue = Data()
    private var frame: Data
    /// Photos in the camera's memory that the computer has not let go. It takes no more once that is full.
    public private(set) var held: Set<UInt32> = []
    static let memoryRoom = 40
    public private(set) var isInMovieMode = false
    private var burst: Task<Void, Never>?
    private var shots: UInt32 = 0

    private let offersShutterCount: Bool
    private var card: [StoredFile] = []
    private var readDelay = Duration.zero
    private var shutterDelay = Duration.zero
    private var isPressedAtGoodbye = false

    public init(photo: Data, frame: Data, offersShutterCount: Bool = true, hasBulbCommand: Bool = true,
                model: String = "Canon EOS R5", hasModeDial: Bool = false) {
        (self.model, self.hasModeDial) = (model, hasModeDial)
        self.offersShutterCount = offersShutterCount
        self.hasBulbCommand = hasBulbCommand
        self.photo = photo
        self.frame = frame
    }

    /// A file on the simulated memory card.
    public struct StoredFile: Sendable {
        let name: String
        /// The camera's clock, as if it were GMT.
        let taken: Date
        let data: Data
        let thumbnail: Data

        public init(name: String, taken: Date, data: Data, thumbnail: Data = Data()) {
            (self.name, self.taken, self.data, self.thumbnail) = (name, taken, data, thumbnail)
        }

        var format: UInt16 {
            switch (name as NSString).pathExtension {
            case "JPG": return 0x3801
            case "CR3": return 0xB108
            default: return 0xB982
            }
        }
    }

    public func insertCard(_ files: [StoredFile]) { card = files }

    /// Takes a photo with the camera's own button while the cable is out.
    public func shootUnplugged(name: String, taken: Date) {
        card.append(StoredFile(name: name, taken: taken, data: photo))
    }

    /// How long each part of a file takes, as it would over a real cable.
    public func setReadDelay(_ delay: Duration) { readDelay = delay }

    /// A real camera needs a moment for each photo.
    public func setShutterDelay(_ delay: Duration) { shutterDelay = delay }

    /// Someone presses the camera's own button just when the computer ends the live view.
    public func pressButtonAtGoodbye() { isPressedAtGoodbye = true }

    public func setFrame(_ frame: Data) { self.frame = frame }

    /// What the next shots look like.
    public func setPhoto(_ photo: Data) { self.photo = photo }

    /// As if someone turned a dial on the camera.
    public func change(_ property: CanonProperty, to value: UInt32) {
        values[property] = value
        announce(property, value)
        if property == .exposureMode { followMode() }
        meter()
    }

    /// As if someone held the camera another way.
    public func hold(roll: Double, pitch: Double = 0) { level = (roll, pitch) }

    /// As some seconds after the last half press.
    public func restMeter() {
        isMeterAwake = false
        if !metered.isEmpty { reportMeter() }
    }

    public func setLevelWaits(_ waits: Bool) { levelWaits = waits }

    public func setUsesBothCards(_ uses: Bool) { usesBothCards = uses }

    public func setReleaseAnswer(_ answer: UInt32) { releaseAnswer = answer }

    public func setCanFocus(_ canFocus: Bool) { self.canFocus = canFocus }

    /// Makes the next calls to an operation answer with these response codes.
    public func fail(_ operation: UInt16, with codes: [UInt16]) { failures[operation] = codes }

    /// Makes every call fail, as when the cable is out. Photos stay on the card.
    public func setUnplugged(_ isUnplugged: Bool) {
        self.isUnplugged = isUnplugged
        if isUnplugged { burst?.cancel() }
    }

    /// Gives a photo's handle to another photo.
    public func rename(_ handle: UInt32, to name: String) { names[handle] = name }

    public func send(_ operation: UInt16, _ parameters: [UInt32], payload: Data?) async throws -> PTPReply {
        if isUnplugged { throw CameraError.disconnected }
        calls.append(Call(operation: operation, parameters: parameters))
        if let code = failures[operation]?.first {
            failures[operation]?.removeFirst()
            return PTPReply(code: code)
        }
        switch operation {
        case CanonOperation.setRemoteMode:
            remoteMode = parameters[0]
        case CanonOperation.setEventMode where parameters[0] == 2: break
        case CanonOperation.overruleDial:
            guard hasModeDial else { return PTPReply(code: PTPResponse.operationNotSupported) }
            isDialOverruled = parameters[0] == 1
        case CanonOperation.release:
            guard support == .old else { return PTPReply(code: PTPResponse.operationNotSupported) }
            if releaseAnswer == 0 { shoot() }
            return PTPReply(code: PTPResponse.ok, parameters: [releaseAnswer])
        case CanonOperation.releaseOn where support == .old || support == .notControllable:
            return PTPReply(code: PTPResponse.operationNotSupported)
        case CanonOperation.releaseOn where support == .compact:
            guard parameters[0] == 3 else { return PTPReply(code: 0x2002) }
            shoot()
        case CanonOperation.setEventMode where parameters[0] == 1:
            for (property, value) in values { announce(property, value) }
            if offersShutterCount { announceShutterCount() }
            followMode()
            // Some bodies list an ISO that nobody has a name for.
            announceChoices(.iso, (model == "Canon EOS 77D" ? [0, 1] : [0]) + [0x48, 0x4B, 0x4D, 0x50, 0x53, 0x55, 0x58, 0x5B, 0x5D, 0x60])
            announceChoices(.exposureCompensation, [0xF8, 0xFB, 0xFD, 0, 3, 5, 8])
            if hasModeDial {
                announce(.modeDial, values[.exposureMode]!)
                announceChoices(.modeDial, [0, 1, 2, 3, 4, 7, 0x37])
            } else {
                announceChoices(.exposureMode, [0, 1, 2, 3, 4, 0x37])
            }
            announceChoices(.whiteBalance, [0, 23, 1, 8, 2, 3, 4, 5, 9])
            announceChoices(.kelvin, (25...100).map { $0 * 100 })
            announceChoices(.drive, [0, 0x12, 4, 5, 0x10, 0x11])
            announceChoices(.metering, [3, 4, 1, 5])
            announceChoices(.pictureStyle, [0x87, 0x81, 0x82, 0x83, 0x88, 0x84, 0x85, 0x86])
            announceChoices(.focusMode, [0, 1])
            announceChoices(.colorSpace, [1, 2])
            announceChoices(.aspectRatio, [0, 0xD, 1, 2, 7])
            announceChoices(.noiseReduction, [0, 1, 2, 3])
            announceChoices(.autoLighting, [0x10303, 0x10101, 0x10000, 0x10202])
            announceChoices(.shutterType, [3, 0, 2])
            announceChoices(.silentShutter, [0, 1])
            announceChoices(.continuousFocus, [0, 1])
            announceChoices(.reviewTime, [0, 2, 4, 8, 0xFF])
            announceChoices(.autoPowerOff, [30, 60, 180, 300, 600, 0])
            announceChoices(.focusArea, [10, 1, 5, 6, 4, 2])
            announceQualities()
        case CanonOperation.getEvents:
            var data = queue
            data.append(le: UInt32(8))
            data.append(le: UInt32(0))
            queue.removeAll()
            return PTPReply(code: PTPResponse.ok, data: data)
        case CanonOperation.setProperty:
            guard let payload, payload.count >= 12 else { return PTPReply(code: 0x2002) }
            let fields = [UInt8](payload)
            func word(_ at: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(fields[at + $1]) << (8 * UInt32($1)) } }
            guard let property = CanonProperty(rawValue: word(4)) else { return PTPReply(code: 0x200A) }
            if property == .modeDial {
                guard isDialOverruled else { return PTPReply(code: PTPResponse.accessDenied) }
                change(.exposureMode, to: word(8))
            }
            if property == .exposureMode, hasModeDial { return PTPReply(code: PTPResponse.accessDenied) }
            if property == .recording {
                guard isInMovieMode else { return PTPReply(code: 0x2002) }
                if values[.recording] == 4, word(8) == 0 { store([("MP4", 0xB982)]) }
            }
            if property == .quality {
                guard payload.count == 12 + 16 * Int(word(8)) else { return PTPReply(code: 0x2002) }
                values[property] = Self.quality((0..<Int(word(8))).map { file in (1..<4).map { word(12 + file * 16 + $0 * 4) } })
            } else {
                // On Fv, the wrong code for Auto must not pass unnoticed.
                let offered = values[.exposureMode] == 0x37 ? [.shutterSpeed: Self.shutterSpeeds, .aperture: Self.apertures][property] : nil
                if let offered, !offered.contains(word(8)), word(8) != Self.auto[property] { return PTPReply(code: 0x201C) }
                values[property] = word(8)
            }
            announce(property, values[property]!)
            if property == .exposureMode { followMode() }
            if property == .liveViewOutput, isPressedAtGoodbye {
                isPressedAtGoodbye = false
                shoot()
            }
            meter()
        case CanonOperation.reportDisplay:
            reportsDisplay = parameters[0] == 0x000E
            metered = []
            meter()
        case CanonOperation.reportLevel:
            levelWaits = parameters[0] == 0
        case CanonOperation.requestProperty:
            announceShutterCount()
        case CanonOperation.releaseOn where values[.captureDestination] == 4 && held.count >= Self.memoryRoom:
            return PTPReply(code: PTPResponse.deviceBusy)
        case CanonOperation.releaseOn where parameters[0] == 1:
            guard !isMeterAwake else { break }
            isMeterAwake = true
            metered = []
            meter()
        case CanonOperation.releaseOn where parameters[0] == 2 && values[.exposureMode] == 4:
            bulbBegan = bulbBegan ?? .now
        case CanonOperation.releaseOn where parameters[0] == 2:
            if shutterDelay > .zero { try? await Task.sleep(for: shutterDelay) }
            shoot()
            // In a continuous drive mode it goes on until the button comes up.
            guard [0x12, 4, 5].contains(values[.drive]) else { break }
            burst?.cancel()
            burst = Task {
                while (try? await Task.sleep(for: .milliseconds(100))) != nil { shoot() }
            }
        case CanonOperation.releaseOff:
            if parameters[0] == 2, let bulbBegan {
                lastBulb = .now - bulbBegan
                self.bulbBegan = nil
                shoot()
            }
            burst?.cancel()
        case CanonOperation.getLiveView:
            guard values[.liveViewOutput] == (needsOwnOutput ? 8 : 2) else { return PTPReply(code: PTPResponse.canonNotReady) }
            try await Task.sleep(for: .milliseconds(30))
            var data = Data()
            for word in [16, 5, UInt32(zoomCorner.x), UInt32(zoomCorner.y)] { data.append(le: word) }
            // One focus frame, as large as a tenth of the picture.
            let size = CGSize(width: Self.sensor.width / 12, height: Self.sensor.height / 8)
            let corner = [min(max(focusPoint.x * Self.sensor.width - size.width / 2, 0), Self.sensor.width - size.width),
                          min(max(focusPoint.y * Self.sensor.height - size.height / 2, 0), Self.sensor.height - size.height)]
            for word in [36, 8, 1, focusState == 0 ? 0x10 : focusState, 0, UInt32(corner[0]), UInt32(corner[1]),
                         UInt32(size.width), UInt32(size.height)] { data.append(le: word) }
            if let level, !levelWaits {
                func hundredths(_ degrees: Double) -> UInt32 { UInt32((degrees + (degrees < 0 ? 360 : 0)) * 100) }
                for word in [24, 0x10, 2, 0, hundredths(level.roll), hundredths(level.pitch)] { data.append(le: word) }
            }
            data.append(le: UInt32(frame.count + 8))
            data.append(le: UInt32(1))
            data.append(frame)
            return PTPReply(code: PTPResponse.ok, data: data)
        case CardOperation.getStorageIDs:
            // The second slot is empty.
            return PTPReply(code: PTPResponse.ok, data: list([0x0001_0001, 0x0002_0000]))
        case CardOperation.getFolder:
            return PTPReply(code: PTPResponse.ok, data: folder(parameters[1]))
        case CardOperation.getObjectHandles:
            return PTPReply(code: PTPResponse.ok, data: list([Self.dcim, Self.photoFolder] + card.indices.map(Self.handle)))
        case CardOperation.getObjectInfo:
            // A photo from this session is known by the name in its event.
            let shot = names[parameters[0]].map { StoredFile(name: $0, taken: .now, data: picture(parameters[0])) }
            guard let info = shot.map({ describe($0) }) ?? info(of: parameters[0]) else { return PTPReply(code: 0x2009) }
            return PTPReply(code: PTPResponse.ok, data: info)
        case CardOperation.getThumb:
            guard let file = stored(parameters[0]) else { return PTPReply(code: 0x2009) }
            return PTPReply(code: PTPResponse.ok, data: file.thumbnail)
        case CanonOperation.getPartialObject:
            if readDelay > .zero { try? await Task.sleep(for: readDelay) }
            let photo = stored(parameters[0])?.data ?? picture(parameters[0])
            let start = min(Int(parameters[1]), photo.count)
            let end = min(start + Int(parameters[2]), photo.count)
            return PTPReply(code: PTPResponse.ok, data: photo.subdata(in: start..<end))
        case PTPOperation.getDeviceInfo:
            return PTPReply(code: PTPResponse.ok, data: deviceInfo())
        case CanonOperation.focusPoint:
            focusPoint = CGPoint(x: Double(parameters[1]) / Self.sensor.width, y: Double(parameters[2]) / Self.sensor.height)
            focusState = 0
        case CanonOperation.focus:
            try await Task.sleep(for: .milliseconds(120))
            if canFocus {
                focusState = 1
                lens = 100
            }
            meter()
        case CanonOperation.moveFocus:
            guard let step = [1: 1, 2: 4, 3: 10][Int(parameters[0] & 0xF)] else { return PTPReply(code: 0x2002) }
            lens += parameters[0] & 0x8000 == 0 ? -step : step
            focusState = 0
        case CanonOperation.zoom:
            zoomFactor = Int(parameters[0])
        case CanonOperation.zoomPosition:
            zoomCorner = CGPoint(x: Double(parameters[0]), y: Double(parameters[1]))
        case CanonOperation.movieModeOn: isInMovieMode = true
        case CanonOperation.movieModeOff: isInMovieMode = false
        case CanonOperation.startBulb:
            guard hasBulbCommand, values[.exposureMode] == 4, bulbBegan == nil else { return PTPReply(code: 0x2002) }
            bulbBegan = .now
        case CanonOperation.endBulb:
            guard let bulbBegan else { return PTPReply(code: 0x2002) }
            lastBulb = .now - bulbBegan
            self.bulbBegan = nil
            shoot()
        case CanonOperation.transferComplete:
            guard held.remove(parameters[0]) != nil else { return PTPReply(code: 0x2009) }
        default:
            break
        }
        return PTPReply(code: PTPResponse.ok)
    }

    // MARK: The memory card

    private static let dcim: UInt32 = 0x8000_0000
    private static let photoFolder: UInt32 = 0x8010_0000
    /// Canon's folder listing counts time in another zone than the camera shows.
    private static let listingShift: TimeInterval = -3600

    private static func handle(_ index: Int) -> UInt32 { 0x8010_0001 + UInt32(index) }

    private func stored(_ handle: UInt32) -> StoredFile? {
        guard handle > Self.photoFolder, handle < 0x9000_0000 else { return nil }
        let index = Int(handle - Self.photoFolder) - 1
        return card.indices.contains(index) ? card[index] : nil
    }

    private func picture(_ handle: UInt32) -> Data { pictures.last { $0.handle == handle }?.data ?? photo }

    private func list(_ words: [UInt32]) -> Data {
        var data = Data()
        for word in [UInt32(words.count)] + words { data.append(le: word) }
        return data
    }

    private func folder(_ handle: UInt32) -> Data {
        var entries: [(UInt32, UInt16, Int, String, Date)] = []
        switch handle {
        case .max: entries = [(Self.dcim, 0x3001, 0, "DCIM", .init(timeIntervalSince1970: 0)),
                              (0x8800_0000, 0x3001, 0, "MISC", .init(timeIntervalSince1970: 0))]
        case Self.dcim: entries = [(Self.photoFolder, 0x3001, 0, "100EOSR5", .init(timeIntervalSince1970: 0))]
        case Self.photoFolder:
            entries = card.enumerated().map { (Self.handle($0), $1.format, $1.data.count, $1.name, $1.taken + Self.listingShift) }
        default: break
        }
        var data = Data()
        data.append(le: UInt32(entries.count))
        for (handle, format, size, name, time) in entries {
            for word in [56, handle, 0x0001_0001, UInt32(format), 0, 0, UInt32(size), 0, 0] { data.append(le: UInt32(word)) }
            data.append(Data(name.utf8.prefix(15)))
            data.append(Data(count: 16 - min(name.utf8.count, 15)))
            data.append(le: UInt32(max(0, time.timeIntervalSince1970)))
        }
        return data
    }

    private func info(of handle: UInt32) -> Data? {
        let file = stored(handle)
        guard file != nil || handle == Self.dcim || handle == Self.photoFolder else { return nil }
        return describe(file)
    }

    private func describe(_ file: StoredFile?) -> Data {
        ObjectInfo.data(format: file?.format ?? 0x3001, size: file?.data.count ?? 0, name: file?.name ?? "DCIM",
                        taken: file.map { Self.clock.string(from: $0.taken) } ?? "")
    }

    private static let clock: DateFormatter = {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = TimeZone(secondsFromGMT: 0)
        clock.dateFormat = "yyyyMMdd'T'HHmmss"
        return clock
    }()

    private func record(_ code: UInt32, _ body: Data) {
        queue.append(le: UInt32(body.count + 8))
        queue.append(le: code)
        queue.append(body)
    }

    private func announce(_ property: CanonProperty, _ value: UInt32) {
        var body = Data()
        body.append(le: property.rawValue)
        if property == .quality { body.append(Self.qualityData(value)) } else { body.append(le: value) }
        record(0xC189, body)
    }

    /// What leaves each of them to the camera on Fv, as an EOS R5 has it.
    private static let auto: [CanonProperty: UInt32] = [.shutterSpeed: 4, .aperture: 0xFF, .iso: 0]

    /// The camera chooses the shutter speed or aperture itself in some modes, and then offers no values for it.
    private func followMode() {
        let mode = values[.exposureMode], isFlexible = mode == 0x37
        if isFlexible != (beforeFv != nil) {
            // On Fv everything starts on Auto, and what was set by hand comes back afterwards.
            let new = isFlexible ? Self.auto : beforeFv ?? [:]
            beforeFv = isFlexible ? values.filter { new.keys.contains($0.key) } : nil
            for (property, value) in new {
                values[property] = value
                announce(property, value)
            }
        }
        announceChoices(.shutterSpeed, isFlexible ? [4] + Self.shutterSpeeds : [0, 2].contains(mode) ? [] : Self.shutterSpeeds)
        announceChoices(.aperture, isFlexible ? [0xFF] + Self.apertures : [0, 1].contains(mode) ? [] : Self.apertures)
    }

    /// Chooses what the mode leaves to the camera. The scene is four stops brighter at the right edge than at
    /// the left, and 1/125, f/5.6 and ISO 100 suit its middle.
    private func meter() {
        guard reportsDisplay, isMeterAwake else { return }
        let mode = values[.exposureMode], light = Int((focusPoint.x - 0.5) * 4 * 8)
        var shutter = Int(values[.shutterSpeed] ?? 0x70), aperture = Int(values[.aperture] ?? 0x30), iso = Int(values[.iso] ?? 0x48)
        let wanted = 0x70 + 0x30 - 0x48 + light - Int(Int8(truncatingIfNeeded: values[.exposureCompensation] ?? 0))
        let hasAutoISO = iso == 0
        if hasAutoISO { iso = 0x58 }
        switch mode {
        case 0x37:
            // The aperture stays in the middle if the shutter speed can follow the light, and ISO comes last.
            let isShutterAuto = shutter == 4, isApertureAuto = aperture == 0xFF
            if isApertureAuto { aperture = isShutterAuto ? 0x30 : wanted + iso - shutter }
            aperture = isApertureAuto ? min(max(aperture, 0x20), 0x50) : aperture
            if isShutterAuto { shutter = wanted + iso - aperture } else if hasAutoISO { iso = shutter + aperture - wanted }
        case 0: (aperture, shutter) = (0x30, wanted + iso - 0x30)
        case 1: aperture = wanted + iso - shutter
        case 2: shutter = wanted + iso - aperture
        default: if hasAutoISO { iso = shutter + aperture - wanted }
        }
        let now = [UInt32(min(max(shutter, 0x10), 0xA0)), UInt32(min(max(aperture, 0x20), 0x50)), UInt32(min(max(iso, 0x48), 0x90))]
        guard now != metered else { return }
        metered = now
        reportMeter()
    }

    private func reportMeter() {
        let now = metered, light: UInt8 = isMeterAwake ? 1 : 0
        var body = Data()
        body.append(le: UInt32(8 + 7 + 9 + 7))
        body.append(le: UInt16(0x000E))
        body.append(le: UInt16(0))
        body.append(Data([light, 1, 0xA0, 0x10, 0, UInt8(now[0]), 0]))
        body.append(Data([light, 1, 0, 0x50, 0, 0x20, 0, UInt8(now[1]), 0]))
        body.append(Data([light, 1, 0, UInt8(now[2]), UInt8(now[2]), 0x28, 0]))
        record(0xC1A5, body)
    }

    private func announceShutterCount() {
        var body = Data()
        for word: UInt32 in [0xD167, 16, 1, 12_000, 48_000] { body.append(le: word) }
        record(0xC189, body)
    }

    private func announceChoices(_ property: CanonProperty, _ choices: [UInt32]) {
        var body = Data()
        for word in [property.rawValue, 3, UInt32(choices.count)] + choices { body.append(le: word) }
        record(0xC18A, body)
    }

    private func announceQualities() {
        // As an R5 lists them: each JPEG alone and with each RAW.
        let raws: [UInt32] = [0xC004, 0xC003], jpegs: [UInt32] = [0x8003, 0x8002, 0x8013, 0x8012, 0x80E3, 0x80E2, 0x80F3]
        let choices = jpegs + raws.flatMap { raw in jpegs.map { raw | $0 << 16 } } + raws
        var body = Data()
        for word in [CanonProperty.quality.rawValue, 3, UInt32(choices.count)] { body.append(le: word) }
        for choice in choices { body.append(Self.qualityData(choice)) }
        record(0xC18A, body)
    }

    private static func qualityData(_ code: UInt32) -> Data {
        let files = [code & 0xFFFF, code >> 16].filter { $0 != 0 }
        var data = Data()
        data.append(le: UInt32(files.count))
        for file in files {
            for word in [16, file & 0x4000 != 0 ? 6 : 1, file >> 4 & 0x3F, file & 0xF] { data.append(le: UInt32(word)) }
        }
        return data
    }

    /// - Parameter files: kind, size and compression of each.
    private static func quality(_ files: [[UInt32]]) -> UInt32 {
        files.enumerated().reduce(0) { code, item in
            code | (0x8000 | (item.element[0] == 6 ? 0x4000 : 0) | item.element[1] << 4 | item.element[2]) << (16 * UInt32(item.offset))
        }
    }

    private var needsOwnOutput: Bool { support == .compact && !["EOS M6 Mark II", "EOS M50 Mark II"].contains(CameraModel.canon(model)?.name) }

    private func deviceInfo() -> Data {
        var operations = Self.operations.filter { hasBulbCommand || ![CanonOperation.startBulb, CanonOperation.endBulb].contains($0) }
        if hasModeDial { operations.append(CanonOperation.overruleDial) }
        if [.old, .notControllable].contains(support) { operations.removeAll { [CanonOperation.releaseOn, CanonOperation.focusPoint].contains($0) } }
        if support == .old { operations.append(CanonOperation.release) }
        func text(_ text: String) -> Data {
            var data = Data([UInt8(text.utf16.count + 1)])
            for unit in Array(text.utf16) + [0] { data.append(le: unit) }
            return data
        }
        var data = Data(count: 8)
        data.append(0)
        data.append(Data(count: 2))
        data.append(le: UInt32(operations.count))
        operations.forEach { data.append(le: $0) }
        for _ in 0..<4 { data.append(le: UInt32(0)) }
        return data + text("Canon.Inc") + text(model)
    }

    private func shoot() {
        exposures.append((values, lens, .now))
        values[.availableShots] = max(values[.availableShots] ?? 1, 1) - 1
        announce(.availableShots, values[.availableShots]!)
        // As the R5 does, a RAW and its JPEG come as two files with one name.
        let quality = values[.quality]!
        let files = [quality & 0xFFFF, quality >> 16].filter { $0 != 0 }
        store(files.map { $0 & 0x4000 != 0 ? ("CR3", 0xB108) : ("JPG", 0x3801) })
    }

    private func store(_ files: [(type: String, format: UInt32)]) {
        shots += 1
        for (index, file) in files.enumerated() {
            let fileName = String(format: "DEMO%04d.", shots) + file.type
            let name = Data(fileName.utf8) + Data([0]), handle = shots + UInt32(index) << 24
            announceFile(0x9000_0000 + handle, on: 0x0002_0001, fileName, file.format, name)
            if usesBothCards { announceFile(0xA000_0000 + handle, on: 0x0001_0001, fileName, file.format, name) }
        }
    }

    private func announceFile(_ handle: UInt32, on card: UInt32, _ fileName: String, _ format: UInt32, _ name: Data) {
        names[handle] = fileName
        pictures = pictures.suffix(2 * Self.memoryRoom - 1) + [(handle, photo)]
        var body = Data()
        if values[.captureDestination] == 4 {
            for word in [handle, format, 0, UInt32(photo.count), 0] { body.append(le: word) }
            held.insert(handle)
            record(0xC186, body + name)
        } else {
            for word in [handle, card, format, 0, 0, UInt32(photo.count), 0, 0, 0] { body.append(le: word) }
            record(0xC1A7, body + name)
        }
    }
}
