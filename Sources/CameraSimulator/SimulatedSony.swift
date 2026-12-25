import Foundation
import SonyPTP

/// Stands in for a Sony camera on PC Remote. The older body describes itself with the words of a real ILCE-5100. How fast it
/// answers, and what it does with a wrong command, is made up, or as others tell it.
public actor SimulatedSony: PTPTransport {
    public enum Body: Sendable {
        /// Exposure values can only be turned in steps, and photos go to the computer alone.
        case a5100
        /// Takes every value as it is, and has a place to focus on and a card to write to.
        case lr1
    }

    public let body: Body
    public private(set) var hasCrashed = false
    /// Set when a command came that would have erased the card. Nothing in this app may ever do that.
    public private(set) var hasErasedCard = false
    public private(set) var entries: [UInt16: SonyEntry] = [:]
    private var order: [UInt16] = []
    private let controls: [UInt16]

    public private(set) var photo: Data
    private var frame: Data
    private var step = 0
    private var isUnplugged = false
    private var failures: [UInt16: [UInt16]] = [:]
    public private(set) var calls: [UInt16] = []

    /// Photos that are in the camera and nowhere else, oldest first.
    public private(set) var memory: [(name: String, format: UInt16, data: Data)] = []
    /// As the computer would find them with a card reader.
    public private(set) var card: [String] = []
    private var isMakingPhotos = 0
    private var number = 0
    /// How the camera was set for each photo.
    public private(set) var exposures: [[UInt16: Int64]] = []
    private var burst: Task<Void, Never>?
    private var isHalfDown = false, isFullDown = false
    public private(set) var isBulbOpen = false
    public private(set) var focusPlace: CGPoint?
    public private(set) var lens = 0
    /// Which way the zoom motor runs, and all the ways it has run.
    public private(set) var zoomRuns: [Int] = []
    private var frameAt = ContinuousClock.now

    /// Whether the picture can be made sharp.
    private var canFocus = true
    private var takesManySteps = true
    /// Refuses live view by stalling the cable, as a real A5100 did in Movie mode. This one always does so there.
    private var stallsLiveView = false
    /// The command after a stall is lost on its way.
    private var isStalled = false
    private var turnedAt = ContinuousClock.now - .seconds(9)
    private var closing: Task<Void, Never>?
    /// How many more reports list zeros, as in the first moments after connecting.
    private var emptyReports = 0
    private var turnTime = Duration.milliseconds(30)
    /// What the lens and the body really have. The camera's lists say more, or nothing.
    private var apertures: [Int64] = [350, 400, 450, 500, 560, 630, 710, 800, 900, 1000, 1100, 1300, 1400, 1600, 1800, 2000, 2200]
    private var isos: [Int64] = [0xFF_FFFF, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25600]
    private static let thirds: [Int64] = [0, 300, 700, 1000, 1300, 1700, 2000, 2300, 2700, 3000]
    private static let speeds: [Int64] = {
        func over(_ bottom: Int64) -> (Int64) -> Int64 { { $0 << 16 | bottom } }
        let whole: [Int64] = [30, 25, 20, 15, 13, 10, 8, 6, 5, 4]
        let parts: [Int64] = [3, 4, 5, 6, 8, 10, 13, 15, 20, 25, 30, 40, 50, 60, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600,
                              2000, 2500, 3200, 4000]
        var speeds = whole.map(over(1))
        speeds += [over(10)(32), over(10)(25), over(1)(2), over(10)(16), over(10)(13), over(1)(1)]
        speeds += [8, 6, 5, 4].map(over(10))
        return speeds + parts.map { 1 << 16 | $0 }
    }()

    public init(_ body: Body = .a5100, photo: Data, frame: Data) {
        (self.body, self.photo, self.frame) = (body, photo, frame)
        controls = body == .a5100 ? [0xD2C1, 0xD2C2, 0xD2C3, 0xD2C8, 0xD2C5, 0xD2C7] : [0xD2C1, 0xD2C2, 0xD2C3, 0xD2C8, 0xD2C7, 0xD2CA, 0xD2D1, 0xD2DC, 0xD2DD]
        if body == .a5100, let real = SonyReport(Self.realA5100) {
            (order, entries) = (real.order, real.entries)
            // It was in Movie mode, with an empty battery. In M, more of it can be changed.
            for (code, value) in Self.onM { entries[code]?.value = value }
            for code: UInt16 in [0x5004, 0x5005, 0x5013, 0xD203] { entries[code]?.state = .on }
        } else {
            order = Self.newerBody.map(\.key)
            entries = Dictionary(uniqueKeysWithValues: Self.newerBody.map { ($0.key, $0.value) })
        }
        let (free, metered) = Self.follow(entries[0x500E]?.value ?? 1)
        for code in free { entries[code]?.state = .on }
        for (code, value) in metered {
            entries[code]?.state = .shown
            entries[code]?.value = value
        }
    }

    // MARK: For tests and the demo

    public func setPhoto(_ photo: Data) { self.photo = photo }
    public func setFrame(_ frame: Data) { self.frame = frame }
    public func setCanFocus(_ canFocus: Bool) { self.canFocus = canFocus }
    /// Whether a dial turns by as many steps as it is told, or by one each time.
    public func setTakesManySteps(_ takes: Bool) { takesManySteps = takes }
    public func setTurnTime(_ time: Duration) { turnTime = time }
    public func setStallsLiveView(_ stalls: Bool) { stallsLiveView = stalls }
    public func setEmptyReports(_ count: Int) { emptyReports = count }
    public func fail(_ operation: UInt16, with codes: [UInt16]) { failures[operation] = codes }
    public func value(_ property: SonyProperty) -> Int64? { entries[property.rawValue]?.value }

    /// Makes every call fail, as when the cable is out. The memory for photos is lost with it.
    public func setUnplugged(_ isUnplugged: Bool) {
        self.isUnplugged = isUnplugged
        guard isUnplugged else { return }
        burst?.cancel()
        (step, memory) = (0, [])
        countPhotos()
    }

    /// As if someone turned something on the camera.
    public func change(_ property: SonyProperty, to value: Int64) {
        entries[property.rawValue]?.value = value
        if property == .mode { followMode() }
    }

    /// Takes a photo with the camera's own button.
    public func pressButton() { shoot() }

    // MARK: Commands

    public func send(_ operation: UInt16, _ parameters: [UInt32], payload: Data?) async throws -> PTPReply {
        if isUnplugged { throw CameraError.disconnected }
        if hasCrashed { throw CameraError.noReply }
        if isStalled {
            isStalled = false
            throw CameraError.malformedReply
        }
        calls.append(operation)
        if let code = failures[operation]?.first {
            failures[operation]?.removeFirst()
            return PTPReply(code: code)
        }
        let unknown = PTPReply(code: 0x2005)
        switch operation {
        case PTPOperation.getDeviceInfo:
            return PTPReply(code: PTPResponse.ok, data: Self.deviceInfo(body == .a5100 ? "ILCE-5100" : "ILX-LR1"))
        case SonyOperation.connect:
            guard Int(parameters[0]) <= step + 1 else { return unknown }
            step = Int(parameters[0])
            return PTPReply(code: PTPResponse.ok, data: Data(count: 8))
        case SonyOperation.getAbilities:
            guard step >= 2 else { return unknown }
            var data = Data()
            data.append(le: UInt16(body == .a5100 ? 0x00C8 : 0x012C))
            for codes in [order, controls] {
                data.append(le: UInt32(codes.count))
                codes.forEach { data.append(le: $0) }
            }
            return PTPReply(code: PTPResponse.ok, data: data)
        case SonyOperation.getProperties:
            guard step == 3 else { return unknown }
            guard emptyReports > 0 else { return PTPReply(code: PTPResponse.ok, data: report()) }
            emptyReports -= 1
            let empty = order.compactMap { code in
                entries[code].map { entry in
                    var entry = entry
                    if [0x5007, 0xD20D, 0xD21E, 0xD218].contains(code) { entry.value = 0 }
                    return (code, entry)
                }
            }
            return PTPReply(code: PTPResponse.ok, data: Self.report(empty))
        case SonyOperation.setProperty:
            guard step == 3, let payload, let code = UInt16(exactly: parameters[0]) else { return unknown }
            return PTPReply(code: set(code, payload))
        case SonyOperation.control:
            guard step == 3, let payload, let code = UInt16(exactly: parameters[0]) else { return unknown }
            return PTPReply(code: control(code, payload))
        case PTPOperation.getObjectInfo, PTPOperation.getObject:
            let isInfo = operation == PTPOperation.getObjectInfo
            switch parameters[0] {
            case SonyObject.photo:
                guard let first = memory.first else {
                    hasCrashed = true
                    throw CameraError.noReply
                }
                if isInfo { return PTPReply(code: PTPResponse.ok, data: ObjectInfo.data(format: first.format, size: first.data.count, name: first.name)) }
                memory.removeFirst()
                countPhotos()
                return PTPReply(code: PTPResponse.ok, data: first.data)
            case SonyObject.liveView where stallsLiveView || body == .a5100 && (0x8050...0x8054).contains(entries[0x500E]?.value ?? 0):
                isStalled = true
                throw CameraError.malformedReply
            case SonyObject.liveView:
                if isInfo { return PTPReply(code: PTPResponse.ok, data: ObjectInfo.data(format: 0x3801, size: frame.count, name: "")) }
                guard .now - frameAt > .milliseconds(25) else { return PTPReply(code: PTPResponse.accessDenied) }
                frameAt = .now
                var data = Data()
                for word in [136, UInt32(frame.count)] { data.append(le: word) }
                // A wrong start of a picture, as cameras can have one here.
                data.append(contentsOf: [0xFF, 0xD8])
                data.append(Data(count: 136 - data.count))
                data.append(frame)
                data.append(Data(count: 64))
                return PTPReply(code: PTPResponse.ok, data: data)
            default: return PTPReply(code: PTPResponse.invalidObject)
            }
        default: return unknown
        }
    }

    private func set(_ code: UInt16, _ payload: Data) -> UInt16 {
        guard let entry = entries[code] else { return 0x200A }
        let isTurned = body == .a5100 && [0x5007, 0x5010, 0xD20D, 0xD21E].contains(code)
        let value = Self.number(payload, type: entry.type)
        guard !isTurned, entry.state == .on || [0x500A, 0x500B].contains(code), entry.choices.isEmpty || entry.choices.contains(value) else { return 0x201C }
        entries[code]?.value = body == .a5100 && code == 0x500B && value == 0x8002 ? 2 : value
        if code == 0x500E { followMode() }
        if code == 0x5005 { entries[0xD20F]?.state = value == 0x8012 ? .on : .off }
        if code == 0x5004 { entries[0xD203]?.state = value & 0x10 == 0 ? .on : .off }
        return PTPResponse.ok
    }

    private func control(_ code: UInt16, _ payload: Data) -> UInt16 {
        if [0xD2CA, 0xD2E2].contains(code) { hasErasedCard = true }
        if body == .a5100, let dial = dial(code) {
            guard entries[code]?.state == .on, let first = payload.first else { return 0x201C }
            var steps = Int(Int8(bitPattern: first))
            if !takesManySteps { steps = steps.signum() }
            // The real one loses steps that come together or shortly after each other.
            if steps.magnitude > 1 { steps = steps / 2 }
            defer { turnedAt = .now }
            guard .now - turnedAt > .milliseconds(100) else { return PTPResponse.ok }
            Task {
                try? await Task.sleep(for: turnTime)
                // The camera counts in its own list, and then takes the nearest value that it has.
                guard let now = entries[code]?.value, let place = dial.firstIndex(of: now) else { return }
                entries[code]?.value = dial[min(max(place + steps, 0), dial.count - 1)]
            }
            return PTPResponse.ok
        }
        guard controls.contains(code) else { return 0x200A }
        let isDown = payload.first == 2
        switch code {
        case 0xD2C1:
            isHalfDown = isDown
            guard isDown, entries[0x500A]?.value != 1 else { entries[0xD213]?.value = 1; break }
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                if isHalfDown { entries[0xD213]?.value = canFocus ? 2 : 3 }
            }
        case 0xD2C2:
            let wasDown = isFullDown
            isFullDown = isDown
            burst?.cancel()
            guard isDown, !wasDown, entries[0xD213]?.value != 3 else { break }
            shoot()
            guard let drive = entries[0x5013]?.value, [2, 0x8010, 0x8012, 0x8013, 0x8015].contains(drive) else { break }
            burst = Task { while (try? await Task.sleep(for: .milliseconds(100))) != nil { shoot() } }
        case 0xD2C7 where isDown && entries[0x500E]?.value == 1 && entries[0xD20D]?.value == 0: isBulbOpen = true
        case 0xD2C7: break
        case 0xD2C8: entries[0xD21D]?.value = isDown ? 1 : 0
        case 0xD2D1:
            guard entries[0x500A]?.value == 1 else { return 0x2002 }
            lens += Int(Self.number(payload, type: 3))
        case 0xD2DD: zoomRuns.append(Int(Self.number(payload, type: 1)))
        case 0xD2DC:
            let place = Self.number(payload, type: 6)
            focusPlace = CGPoint(x: Double(place >> 16) / 639, y: Double(place & 0xFFFF) / 479)
        default: break
        }
        if isBulbOpen, !isDown, code == 0xD2C2 {
            isBulbOpen = false
            shoot()
        }
        return PTPResponse.ok
    }

    private func dial(_ code: UInt16) -> [Int64]? {
        switch code {
        case 0x5007: return apertures
        case 0x5010: return Self.thirds.reversed().map { -$0 }.dropLast() + Self.thirds
        case 0xD20D: return (entries[0x500E]?.value == 1 ? [0] : []) + Self.speeds
        case 0xD21E: return isos
        default: return nil
        }
    }

    private func shoot() {
        number += 1
        exposures.append(entries.mapValues(\.value))
        let name = String(format: "DSC%05d", number)
        let isRaw: Bool, isJPEG: Bool
        if body == .a5100 {
            // As the real one, which opens them again some seconds later.
            closing?.cancel()
            for code: UInt16 in [0x5004, 0xD211] { entries[code]?.state = .off }
            closing = Task {
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
                for code: UInt16 in [0x5004, 0xD211] { entries[code]?.state = .on }
            }
            let quality = entries[0x5004]?.value ?? 3
            (isRaw, isJPEG) = (quality & 0x10 != 0, quality & 0xF != 0)
        } else {
            let format = entries[0xD253]?.value ?? 3
            (isRaw, isJPEG) = (format != 3, format != 1)
        }
        var files: [(name: String, format: UInt16, data: Data)] = []
        if isRaw { files.append((name + ".ARW", 0xB101, photo + Data(count: 4096))) }
        if isJPEG { files.append((name + ".JPG", 0x3801, photo)) }
        let goesTo = entries[0xD222]?.value ?? 1
        if goesTo & 0x10 != 0 { card += files.map(\.name) }
        guard goesTo & 1 != 0 else { return }
        isMakingPhotos += files.count
        countPhotos()
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !isUnplugged else { return isMakingPhotos = 0 }
            isMakingPhotos -= files.count
            memory += files
            countPhotos()
        }
    }

    /// Without the highest bit while they are still being made.
    private func countPhotos() { entries[0xD215]?.value = memory.isEmpty ? Int64(isMakingPhotos) : 0x8000 | Int64(memory.count) }

    /// What the mode leaves to the photographer, and what the camera then chooses itself.
    private static func follow(_ mode: Int64) -> (free: [UInt16], metered: [UInt16: Int64]) {
        let speed: UInt16 = 0xD20D, aperture: UInt16 = 0x5007, iso: UInt16 = 0xD21E, compensation: UInt16 = 0x5010
        switch mode & 0xFFFF {
        case 1: return ([speed, aperture, iso, compensation], [:])
        case 3: return ([aperture, iso, compensation], [speed: 1 << 16 | 100])
        case 4: return ([speed, iso, compensation], [aperture: 560])
        case 2: return ([iso, compensation], [speed: 1 << 16 | 60, aperture: 400])
        default: return ([], [speed: 1 << 16 | 80, aperture: 500])
        }
    }

    private func followMode() {
        let (free, metered) = Self.follow(entries[0x500E]?.value ?? 1)
        for code: UInt16 in [0xD20D, 0x5007, 0xD21E, 0x5010] { entries[code]?.state = free.contains(code) ? .on : .shown }
        for (code, value) in metered { entries[code]?.value = value }
    }

    // MARK: The report

    private func report() -> Data { Self.report(order.compactMap { code in entries[code].map { (code, $0) } }) }

    /// As the camera lays it out.
    static func report(_ entries: [(UInt16, SonyEntry)]) -> Data {
        var data = Data()
        data.append(le: UInt32(entries.count))
        data.append(le: UInt32(0))
        for (code, entry) in entries {
            data.append(le: code)
            data.append(le: entry.type)
            data.append(entry.isDirect ? 1 : 0)
            data.append(entry.state.rawValue)
            func add(_ value: Int64) { data.append(number(value, type: entry.type)) }
            add(0)
            add(entry.value)
            if let range = entry.range {
                data.append(1)
                for value in [range.low, range.high, range.step] { add(value) }
            } else if !entry.choices.isEmpty {
                data.append(2)
                data.append(le: UInt16(entry.choices.count))
                entry.choices.forEach(add)
            } else {
                data.append(0)
            }
        }
        return data
    }

    private static let sizes: [UInt16: Int] = [1: 1, 2: 1, 3: 2, 4: 2, 5: 4, 6: 4, 7: 8, 8: 8]

    private static func number(_ value: Int64, type: UInt16) -> Data {
        Data((0..<(sizes[type] ?? 0)).map { UInt8(truncatingIfNeeded: value >> (8 * Int64($0))) })
    }

    private static func number(_ data: Data, type: UInt16) -> Int64 {
        let bits = Int64((sizes[type] ?? 0) * 8)
        let value = data.enumerated().reduce(Int64(0)) { $0 | Int64($1.element) << (8 * Int64($1.offset)) }
        return type % 2 == 1 && value >> (bits - 1) & 1 == 1 ? value - (1 << bits) : value
    }

    private static func deviceInfo(_ model: String) -> Data {
        var data = Data()
        data.append(le: UInt16(100))
        data.append(le: UInt32(0x11))
        data.append(le: UInt16(100))
        data.append(0)
        data.append(le: UInt16(0))
        let operations: [UInt16] = [0x1001, 0x1002, 0x1003, 0x1004, 0x1005, 0x1006, 0x1007, 0x1008, 0x1009, 0x100A, 0x9201, 0x9202, 0x9205, 0x9207, 0x9209]
        data.append(le: UInt32(operations.count))
        operations.forEach { data.append(le: $0) }
        for _ in 0..<4 { data.append(le: UInt32(0)) }
        for text in ["Sony Corporation", model, "1.0", "0"] {
            data.append(UInt8(text.utf16.count + 1))
            for unit in Array(text.utf16) + [0] { data.append(le: unit) }
        }
        return data
    }

    // MARK: The bodies

    private static let compensations: [Int64] = {
        let above: [Int64] = [5000, 4700, 4500, 4300, 4000, 3700, 3500, 3300, 3000, 2700, 2500, 2300, 2000, 1700, 1500, 1300, 1000, 700, 500, 300]
        return [0, 1, 2] + above + above.reversed().map { -$0 }
    }()
    private static let listedISOs: [Int64] = {
        let numbers: [Int64] = [0xFF_FFFF, 25, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25600, 102400]
        return numbers + numbers.map { 1 << 24 | $0 }
    }()
    private static let plainISOs = listedISOs.filter { $0 >> 24 == 0 && $0 != 25 }
    private static let allSpeeds: [Int64] = [0] + speeds + [5000, 6400, 8000].map { 1 << 16 | $0 }
    /// From the highest value down, as the camera lists it.
    private static let thirdsOfStops: [Int64] = {
        let above = compensations.filter { $0 >= 300 && $0 % 1000 != 500 }
        return above + [0] + above.reversed().map { -$0 }
    }()

    private static let usualSpeed: Int64 = 1 << 16 | 125
    private static let anyWord = SonyEntry.Range(low: 0, high: 0xFFFF, step: 1), anyNumber = SonyEntry.Range(low: 0, high: 0xFFFF_FFFF, step: 1)
    private static let kelvins = SonyEntry.Range(low: 2500, high: 9900, step: 100), percent = SonyEntry.Range(low: -1, high: 100, step: 1)
    private static let threeStates = SonyEntry.Range(low: 0, high: 2, step: 1)

    private typealias List = KeyValuePairs<UInt16, SonyEntry>
    /// What a real ILCE-5100 with firmware 3.0 answered to 0x9209.
    public static let realA5100 = Data(base64Encoded: """
        JAAAAAAAAAAEUAIAAQACAwIHAAECAxATICMFUAQAAQECAAIAAgwAAgAEABGAEIAGAAGAAoADgASAMIASgCOAB1AEAAAC//+QAQEAAP//AQAKUAQAAAIBAASAAgcAAQACAAMABIAFgAaA\
        B4ALUAQAAAIBAAEAAgMABAABAAKADFAEAAAAAQAAAAIJAAIAAQAEAAMABQABgAOAMYAygA5QBAAAAgEAUIACFQAAgAGAAgADAAQAAQBQgFGAUoBTgFSAQYAHABGAFYAUgBKAE4AWgBeA\
        GIAQUAMAAAEAAAAAAisAAAABAAIAiBNcEpQRzBCgD3QOrA3kDLgLjArECfwI0AekBtwFFAXoA7wC9AEsAdT+DP5E/Rj87Pok+lz5MPgE9zz2dPVI9BzzVPKM8WDwNO9s7qTteOwTUAQA\
        AQABAAEAAh0AAQACABKABYAEgAiACYA3gzeFV4NXhXeDd4URgyGDMYM2gzaFVoNWhXaDdoUQgyCDMIMYgCiAGYApgADSAwAAAQAAAAACGwAAAAEAAgC4C4wKxAn8CNAHpAbcBRQF6AO8\
        AvQBLAHU/gz+RP0Y/Oz6JPpc+TD4BPc89nT1SPQB0gIAAQEBHwIHAAEfERITFBUD0gIAAQEEAQIDAAECAw3SBgAAAv////8ZAAEAAQAAAAD/////AQAAAA7SAgAAAgEDAgoAAQIDCAkK\
        BAUGBw/SBAABAHwVAAABxAmsJmQAENICAAEBgIABeYcBHNICAAEBgIABeYcBEdICAAEBAQECAgABAhPSAgAAAgEBAgYAAQIDBQYHHtIGAAAB////AP///wACHQD///8AGQAAAGQAAAB9\
        AAAAoAAAAMgAAAD6AAAAQAEAAJABAAD0AQAAgAIAACADAADoAwAA4gQAAEAGAADQBwAAxAkAAIAMAACgDwAAiBMAAAAZAABAHwAAECcAAAAyAACAPgAAIE4AAABkAAAAkAEAECcAARvS\
        BAABAQCAAIACEAAAgAGAAoADgASABYAQgCCAIYAwgECAUIBRgFKAU4BggB3SAgAAAgAAAQACAR/SAgAAAgEAAgAAF9ICAAACAQECAgACARjSAQAAAv8AAf9kARnSAgAAAgECAgIAAgHB\
        0gQAgQEBAAEAAgIAAQACAMLSBACBAQEAAQACAgABAAIAw9IEAIEBAQABAAICAAEAAgDI0gQAgQEBAAEAAgIAAQACABLSAgAAAQAAAQAPASHSAgABAQAAAgMAAAECFNIGAAAB////////\
        //8BAAAAAP////8BAAAAFdIEAAABAAAAAAEAAP//AQDF0gQAgwEBAAEAAgIAAQACAMfSBACBAQEAAQACAgABAAIA
        """) ?? Data()
    private static let onM: [UInt16: Int64] = [
        0x500E: 1, 0x5007: 560, 0xD20D: usualSpeed, 0xD21E: 400, 0x500A: 2, 0xD218: 67, 0xD20E: 6, 0xD221: 2,
    ]

    /// Not laid out after a real reply. The codes and values are those that libgphoto2 knows for bodies from 2020 on.
    private static let newerBody: List = [
        0x5005: SonyEntry(type: 4, value: 2, choices: [2, 4, 0x8011, 0x8010, 6, 0x8001, 0x8002, 0x8003, 0x8004, 7, 0x8012, 0x8020, 0x8021, 0x8022]),
        0x5007: SonyEntry(type: 4, value: 560, choices: [280, 320, 350, 400, 450, 500, 560, 630, 710, 800, 900, 1000, 1100, 1300, 1400, 1600, 1800, 2000, 2200]),
        0x500A: SonyEntry(type: 4, value: 2, choices: [1, 2, 0x8004, 0x8006]),
        0x500B: SonyEntry(type: 4, value: 0x8001, choices: [0x8001, 0x8002, 0x8003, 0x8004, 0x8005, 0x8006]),
        0x500E: SonyEntry(type: 6, value: 1, choices: [0x1, 0x1_0002, 0x2_0003, 0x3_0004, 0x4_8000, 0x7_8050]),
        0x5010: SonyEntry(type: 3, value: 0, choices: thirdsOfStops),
        0x5013: SonyEntry(type: 6, value: 1, choices: [1, 0x8010, 2, 0x8015, 0x8012, 0x8004, 0x8005, 0x8337]),
        0xD203: SonyEntry(type: 2, value: 1, choices: [1, 2, 3]),
        0xD20D: SonyEntry(type: 6, value: usualSpeed, choices: allSpeeds),
        0xD20F: SonyEntry(type: 4, state: .off, value: 5500, range: kelvins),
        0xD211: SonyEntry(type: 2, value: 1, choices: [1, 2, 3, 4]),
        0xD213: SonyEntry(type: 2, isDirect: false, state: .shown, value: 1, choices: [1, 2, 3, 5, 6, 7]),
        0xD215: SonyEntry(type: 4, isDirect: false, state: .shown, value: 0, range: anyWord),
        0xD218: SonyEntry(type: 1, isDirect: false, state: .shown, value: 88, range: percent),
        0xD21D: SonyEntry(type: 2, isDirect: false, state: .shown, value: 0, choices: [0, 1, 2]),
        0xD21E: SonyEntry(type: 6, value: 400, choices: plainISOs),
        0xD222: SonyEntry(type: 4, value: 1, choices: [1, 0x11, 0x10]),
        0xD22C: SonyEntry(type: 4, value: 1, choices: [1, 2, 3, 0x101, 0x102, 0x103, 0x104]),
        0xD249: SonyEntry(type: 6, isDirect: false, state: .shown, value: 1234, range: anyNumber),
        0xD252: SonyEntry(type: 2, value: 2, choices: [1, 2, 3, 4]),
        0xD253: SonyEntry(type: 2, value: 2, choices: [1, 2, 3]),
        0xD25A: SonyEntry(type: 2, value: 0, choices: [0, 1]),
        0xD268: SonyEntry(type: 2, value: 1, choices: [1, 2]),
        0xD0DB: SonyEntry(type: 2, value: 1, choices: [1, 2]),
        0xD0DF: SonyEntry(type: 2, value: 1, choices: [1, 2, 3]),
    ]
}
