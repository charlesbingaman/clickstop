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
    ]
    public private(set) var photo: Data
    public private(set) var remoteMode: UInt32 = 0

    private var failures: [UInt16: [UInt16]] = [:]
    private var isUnplugged = false
    private var names: [UInt32: String] = [:]
    private var queue = Data()
    private var frame: Data
    private var held: Set<UInt32> = []
    private var shots: UInt32 = 0

    private let offersShutterCount: Bool
    private var card: [StoredFile] = []

    public init(photo: Data, frame: Data, offersShutterCount: Bool = true) {
        self.offersShutterCount = offersShutterCount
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

    public func setFrame(_ frame: Data) { self.frame = frame }

    /// Makes the next calls to an operation answer with these response codes.
    public func fail(_ operation: UInt16, with codes: [UInt16]) { failures[operation] = codes }

    /// Makes every call fail, as when the cable is out. Photos stay on the card.
    public func setUnplugged(_ isUnplugged: Bool) { self.isUnplugged = isUnplugged }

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
        case CanonOperation.setEventMode where parameters[0] == 1:
            for (property, value) in values { announce(property, value) }
            if offersShutterCount { announceShutterCount() }
            followMode()
            announceChoices(.iso, [0, 0x48, 0x4B, 0x4D, 0x50, 0x53, 0x55, 0x58, 0x5B, 0x5D, 0x60])
            announceChoices(.exposureCompensation, [0xF8, 0xFB, 0xFD, 0, 3, 5, 8])
            announceChoices(.exposureMode, [0, 1, 2, 3, 4, 0x37])
            announceChoices(.whiteBalance, [0, 1, 8, 2, 3, 4, 5, 9])
        case CanonOperation.getEvents:
            var data = queue
            data.append(le: UInt32(8))
            data.append(le: UInt32(0))
            queue.removeAll()
            return PTPReply(code: PTPResponse.ok, data: data)
        case CanonOperation.setProperty:
            guard let payload, payload.count == 12 else { return PTPReply(code: 0x2002) }
            let fields = [UInt8](payload)
            func word(_ at: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(fields[at + $1]) << (8 * UInt32($1)) } }
            guard let property = CanonProperty(rawValue: word(4)) else { return PTPReply(code: 0x200A) }
            values[property] = word(8)
            announce(property, word(8))
            if property == .exposureMode { followMode() }
        case CanonOperation.requestProperty:
            announceShutterCount()
        case CanonOperation.releaseOn where parameters[0] == 2:
            shoot()
        case CanonOperation.getLiveView:
            guard values[.liveViewOutput] == 2 else { return PTPReply(code: PTPResponse.canonNotReady) }
            try await Task.sleep(for: .milliseconds(30))
            var data = Data()
            data.append(le: UInt32(16)) // a segment that is not the picture
            data.append(le: UInt32(5))
            data.append(le: UInt64(0))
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
            let shot = names[parameters[0]].map { StoredFile(name: $0, taken: .now, data: photo) }
            guard let info = shot.map({ describe($0) }) ?? info(of: parameters[0]) else { return PTPReply(code: 0x2009) }
            return PTPReply(code: PTPResponse.ok, data: info)
        case CardOperation.getThumb:
            guard let file = stored(parameters[0]) else { return PTPReply(code: 0x2009) }
            return PTPReply(code: PTPResponse.ok, data: file.thumbnail)
        case CanonOperation.getPartialObject:
            let photo = stored(parameters[0])?.data ?? photo
            let start = min(Int(parameters[1]), photo.count)
            let end = min(start + Int(parameters[2]), photo.count)
            return PTPReply(code: PTPResponse.ok, data: photo.subdata(in: start..<end))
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
        var data = Data()
        data.append(le: UInt32(0x0001_0001))
        data.append(le: file?.format ?? 0x3001)
        data.append(le: UInt16(0))
        data.append(le: UInt32(file?.data.count ?? 0))
        data.append(Data(count: 52 - data.count))
        for text in [file?.name ?? "DCIM", file.map { Self.clock.string(from: $0.taken) } ?? "", ""] {
            let units = text.isEmpty ? [] : Array(text.utf16) + [0]
            data.append(UInt8(units.count))
            units.forEach { data.append(le: $0) }
        }
        return data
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
        body.append(le: value)
        record(0xC189, body)
    }

    /// The camera chooses the shutter speed or aperture itself in some modes, and then offers no values for it.
    private func followMode() {
        let mode = values[.exposureMode]
        announceChoices(.shutterSpeed, [0, 2].contains(mode) ? [] : Self.shutterSpeeds)
        announceChoices(.aperture, [0, 1].contains(mode) ? [] : Self.apertures)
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

    private func shoot() {
        shots += 1
        let fileName = String(format: "DEMO%04d.JPG", shots)
        let name = Data(fileName.utf8) + Data([0])
        let handle = 0x9000_0000 + shots
        names[handle] = fileName
        var body = Data()
        if values[.captureDestination] == 4 {
            for word in [handle, 0x3801, 0, UInt32(photo.count), 0] { body.append(le: word) }
            held.insert(handle)
            record(0xC186, body + name)
        } else {
            for word in [handle, 0x0002_0001, 0x3801, 0, 0, UInt32(photo.count), 0, 0, 0] { body.append(le: word) }
            record(0xC1A7, body + name)
        }
    }
}
