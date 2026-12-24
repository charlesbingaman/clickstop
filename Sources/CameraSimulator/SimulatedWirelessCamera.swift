import CanonPTP
import Foundation
import Wireless
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Puts a simulated camera on a network of its own, inside this computer. The app reaches it through the same sockets as a real
/// one, so that weak and broken connections can be tried without a camera. It imitates what others have written about Canon's
/// cameras, not a real body.
public final class SimulatedWirelessCamera: @unchecked Sendable {
    /// What the person at the camera does when it asks about a computer that it does not know.
    public enum Answer: Sendable, Equatable {
        case ok(after: Duration)
        case cancel
        case nothing
    }

    /// How good the connection is.
    public struct Radio: Sendable {
        /// Nil is as fast as this computer.
        public var bytesPerSecond: Int?
        /// Before each answer.
        public var delay = Duration.zero

        public init(bytesPerSecond: Int? = nil, delay: Duration = .zero) { (self.bytesPerSecond, self.delay) = (bytesPerSecond, delay) }
    }

    private struct State {
        var answer: Answer
        var known: Set<Data> = []
        var radio = Radio()
        var isAway = false
        var isPaused = false
        var isBusy = false
        var waitsForPhone = false
        var lastSearch: ContinuousClock.Instant?
        /// Ends the connection after so many bytes of large answers.
        var cut: Int?
        /// Leaves out so many bytes of the next answer without saying so.
        var gap: Int?
        var channels: [ObjectIdentifier: NetworkChannel] = [:]
        /// The computer that is connected now.
        var guest: NetworkChannel?
        var events: NetworkChannel?
        var visits = 0
        var pongs = 0
        var goodbyes = 0
        var questions = 0
    }

    public let camera: SimulatedCamera
    public let address: CameraAddress
    public static let serial = "012345678901"

    private let lock = NSLock()
    private var state: State
    private let door: Int32, search: Int32, page: Int32
    private let pagePort: UInt16

    public init(_ camera: SimulatedCamera, answer: Answer = .ok(after: .zero)) throws {
        self.camera = camera
        state = State(answer: answer)
        let (door, port) = try Self.listen(), (page, pagePort) = try Self.listen()
        (self.door, self.page, self.pagePort) = (door, page, pagePort)
        search = try NetworkChannel.open(NetworkChannel.datagram)
        address = CameraAddress(host: "127.0.0.1", port: port, searchPort: try Self.bind(search))
        run(on: door) { $0.accept(door) { $0.serve($1) } }
        run(on: page) { $0.accept(page) { $0.describe(on: $1) } }
        let search = search
        run(on: search) { $0.answerSearch(search) }
    }

    deinit {
        state.channels.values.forEach { $0.close() }
        // The threads notice within a moment and close what they wait for.
    }

    // MARK: What can be changed

    private func change<Value>(_ body: (inout State) -> Value) -> Value { lock.withLock { body(&state) } }

    public func setAnswer(_ answer: Answer) { change { $0.answer = answer } }
    public func setRadio(_ radio: Radio) { change { $0.radio = radio } }
    /// It is connected to someone else.
    public func setBusy(_ isBusy: Bool) { change { $0.isBusy = isBusy } }
    public func setWaitsForPhone(_ waits: Bool) { change { $0.waitsForPhone = waits } }
    /// Forgets the computers it knew, as after "Clear settings".
    public func forgetComputers() { change { $0.known = [] } }

    /// Out of reach nothing comes back, but nobody says that the connection has ended either. Back in reach, the old one is gone.
    public func setAway(_ isAway: Bool) {
        change { $0.isAway = isAway }
        if !isAway { drop() }
    }

    /// Nothing gets through for a while, and then it goes on.
    public func pause(_ isPaused: Bool) { change { $0.isPaused = isPaused } }

    /// Ends the connection, as when the camera is turned off.
    public func drop() { change { Array($0.channels.values) }.forEach { $0.close() } }

    /// Ends the connection in the middle of a photo, after so many of its bytes.
    public func cutPhoto(after bytes: Int) { change { $0.cut = bytes } }
    /// Loses bytes of the next large answer, as no real connection should.
    public func loseBytesOfNextAnswer(_ bytes: Int) { change { $0.gap = bytes } }
    public func ping() { try? change { $0.events }?.write(PTPIP.packet(.ping), within: .seconds(1)) }

    public var isConnected: Bool { change { $0.events != nil } }
    /// How often a computer was let in, asked about, said goodbye and answered a ping.
    public var visits: Int { change { $0.visits } }
    public var questions: Int { change { $0.questions } }
    public var goodbyes: Int { change { $0.goodbyes } }
    public var pongs: Int { change { $0.pongs } }

    // MARK: Search

    private func answerSearch(_ socket: Int32) {
        var data = Data(count: 2048), sender = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = data.withUnsafeMutableBytes { bytes in
            NetworkChannel.withAddress(&sender) { address, _ in recvfrom(socket, bytes.baseAddress!, bytes.count, 0, address, &size) }
        }
        let kind = change { $0.waitsForPhone } ? "ICPO-SmartPhoneEOSSystemService:1" : "ICPO-WFTEOSSystemService:1"
        guard count > 0, !change({ $0.isAway }) else { return }
        let question = String(decoding: data.prefix(count), as: UTF8.self)
        guard question.hasPrefix("M-SEARCH"), question.contains(kind) else { return }
        change { $0.lastSearch = .now }
        let answer = Data("""
        HTTP/1.1 200 OK\r\nCache-Control: max-age=1800\r\nEXT:\r\nLocation: http://127.0.0.1:\(pagePort)/upnp/CameraDevDesc.xml\r
        Server: Camera OS/1.0 UPnP/1.0 Canon Device Discovery/1.0\r\nST: urn:schemas-canon-com:service:\(kind)\r
        USN: uuid:00000000-0000-0000-0001-000000000000::urn:schemas-canon-com:service:\(kind)\r\n\r\n
        """.utf8)
        _ = answer.withUnsafeBytes { bytes in
            NetworkChannel.withAddress(&sender) { sendto(socket, bytes.baseAddress!, bytes.count, 0, $0, $1) }
        }
    }

    private func describe(on channel: NetworkChannel) {
        guard (try? channel.readSome(within: .seconds(2)))?.starts(with: Data("GET /upnp/CameraDevDesc.xml ".utf8)) == true else { return }
        let text = """
        <?xml version="1.0"?><root xmlns="urn:schemas-upnp-org:device-1-0"><device><friendlyName>EOSR5_SIMULATED</friendlyName>\
        <manufacturer>Canon</manufacturer><modelName>Canon EOS R5</modelName><serialNumber>\(Self.serial)</serialNumber></device></root>
        """
        try? channel.write(Data("HTTP/1.1 200 OK\r\nContent-Type: text/xml\r\nContent-Length: \(text.utf8.count)\r\n\r\n\(text)".utf8), within: .seconds(2))
    }

    // MARK: Connection

    private func serve(_ channel: NetworkChannel) {
        guard let first = try? PTPIP.next(from: channel, within: .seconds(5)) else { return }
        switch first.kind {
        case .hello: greet(channel, first.body)
        case .eventHello: listen(to: channel)
        default: break
        }
    }

    private func greet(_ channel: NetworkChannel, _ body: Data) {
        // As they are said to do, it does not even answer one that has not searched for it.
        guard let lastSearch = change({ $0.lastSearch }), .now - lastSearch < .seconds(30) else { return wait(on: channel) }
        func refuse(_ reason: UInt8) { try? channel.write(PTPIP.packet(.refusal, Data([reason, 0, 0, 0])), within: .seconds(1)) }
        guard !change({ $0.isBusy || $0.guest != nil }) else { return refuse(2) }
        let computer = Data(body.prefix(16))
        if !change({ $0.known.contains(computer) }) {
            switch change({ state -> Answer in state.questions += 1; return state.answer }) {
            case .ok(let time): if time > .zero, (try? channel.waitForData(within: time)) != false { return }
            case .cancel: return refuse(1)
            case .nothing: return wait(on: channel)
            }
        }
        change { state in
            state.known.insert(computer)
            state.guest = channel
        }
        defer { change { if $0.guest === channel { ($0.guest, $0.events) = (nil, nil) } } }
        var welcome = Data([1, 0, 0, 0]) + Data(repeating: 0xCA, count: 16)
        for unit in Array("EOSR5_SIMULATED".utf16) + [0] { welcome.append(le: unit) }
        welcome.append(le: UInt32(0x0001_0000))
        guard (try? channel.write(PTPIP.packet(.welcome, welcome), within: .seconds(1))) != nil else { return }
        var hasSession = false
        while let request = try? nextRequest(from: channel) {
            guard !change({ $0.isAway }) else { return wait(on: channel) }
            guard let reply = answer(request, &hasSession), (try? send(reply, to: request, on: channel)) != nil else { break }
            if request.operation == PTPOperation.closeSession { change { $0.goodbyes += 1 } }
        }
        change { $0.events }?.close()
    }

    private func listen(to channel: NetworkChannel) {
        guard change({ $0.guest != nil }), (try? channel.write(PTPIP.packet(.eventWelcome), within: .seconds(1))) != nil else { return }
        change { state in
            state.events = channel
            state.visits += 1
        }
        while (try? channel.waitForData(within: nil)) != nil, let packet = try? PTPIP.next(from: channel, within: .seconds(1)) {
            if packet.kind == .pong { change { $0.pongs += 1 } }
        }
    }

    /// Says nothing until the other side gives up.
    private func wait(on channel: NetworkChannel) { while let data = try? channel.readSome(within: .seconds(600)), !data.isEmpty {} }

    private struct Request {
        let operation: UInt16
        let transaction: UInt32
        let parameters: [UInt32]
        let payload: Data?
    }

    private func nextRequest(from channel: NetworkChannel) throws -> Request {
        _ = try channel.waitForData(within: nil)
        let packet = try PTPIP.next(from: channel, within: .seconds(10)), reader = ByteReader(packet.body)
        guard packet.kind == .request, let phase = reader.u32(0), let operation = reader.u16(4), let transaction = reader.u32(6) else {
            throw NetworkFault.unreadable
        }
        var payload: Data?
        if phase == 2 {
            guard try PTPIP.next(from: channel, within: .seconds(10)).kind == .dataStart else { throw NetworkFault.unreadable }
            payload = try PTPIP.next(from: channel, within: .seconds(10)).body.dropFirst(4)
        }
        return Request(operation: operation, transaction: transaction,
                       parameters: stride(from: 10, to: packet.body.count, by: 4).compactMap(reader.u32), payload: payload)
    }

    /// - Returns: nil if the camera itself is gone.
    private func answer(_ request: Request, _ hasSession: inout Bool) -> PTPReply? {
        switch request.operation {
        case PTPOperation.openSession:
            defer { hasSession = true }
            return PTPReply(code: hasSession ? PTPResponse.sessionAlreadyOpen : PTPResponse.ok)
        case PTPOperation.closeSession:
            hasSession = false
            return PTPReply(code: PTPResponse.ok)
        case PTPOperation.getDeviceInfo: break
        default: guard hasSession else { return PTPReply(code: PTPResponse.sessionNotOpen) }
        }
        let done = DispatchSemaphore(value: 0), reply = Box(), camera = camera
        Task.detached {
            reply.value = try? await camera.send(request.operation, request.parameters, payload: request.payload)
            done.signal()
        }
        done.wait()
        return reply.value
    }

    private final class Box: @unchecked Sendable { var value: PTPReply? }

    private func send(_ reply: PTPReply, to request: Request, on channel: NetworkChannel) throws {
        let radio = change { $0.radio }
        if radio.delay > .zero { Thread.sleep(forTimeInterval: radio.delay / .seconds(1)) }
        var number = Data()
        number.append(le: request.transaction)
        if !reply.data.isEmpty {
            let isLarge = reply.data.count > 1000
            let (cut, gap) = change { state -> (Int?, Int?) in
                guard isLarge else { return (nil, nil) }
                defer {
                    state.cut = state.cut.flatMap { $0 >= reply.data.count ? $0 - reply.data.count : nil }
                    state.gap = nil
                }
                return (state.cut, state.gap)
            }
            var start = number
            start.append(le: UInt64(reply.data.count))
            try channel.write(PTPIP.packet(.dataStart, start), within: .seconds(10))
            let data = reply.data.dropLast(gap ?? 0), piece = 32 << 10
            var sent = 0
            while sent < data.count {
                // Out of reach in the middle of a file.
                while change({ $0.isAway || $0.isPaused }) { Thread.sleep(forTimeInterval: 0.02) }
                let part = data.dropFirst(sent).prefix(piece)
                if let cut, sent + part.count > cut {
                    try channel.write(PTPIP.packet(.data, number + part).prefix(12 + max(0, cut - sent)), within: .seconds(10))
                    throw NetworkFault.closed
                }
                sent += part.count
                try channel.write(PTPIP.packet(sent < data.count ? .data : .dataEnd, number + part), within: .seconds(10))
                if let speed = radio.bytesPerSecond { Thread.sleep(forTimeInterval: Double(part.count) / Double(speed)) }
            }
        }
        var end = Data()
        end.append(le: reply.code)
        end.append(number)
        reply.parameters.forEach { end.append(le: $0) }
        try channel.write(PTPIP.packet(.response, end), within: .seconds(10))
    }

    // MARK: Sockets

    private static func bind(_ socket: Int32) throws -> UInt16 {
        var address = try NetworkChannel.address(of: "127.0.0.1", port: 0), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        #if canImport(Darwin)
        let result = NetworkChannel.withAddress(&address) { Darwin.bind(socket, $0, $1) }
        #else
        let result = NetworkChannel.withAddress(&address) { Glibc.bind(socket, $0, $1) }
        #endif
        guard result == 0, NetworkChannel.withAddress(&address, { getsockname(socket, $0, &size); _ = $1 }) == () else { throw NetworkFault.unreachable }
        return address.sin_port.bigEndian
    }

    private static func listen() throws -> (socket: Int32, port: UInt16) {
        let socket = try NetworkChannel.open(SOCK_STREAM), port = try bind(socket)
        #if canImport(Darwin)
        let result = Darwin.listen(socket, 8)
        #else
        let result = Glibc.listen(socket, 8)
        #endif
        guard result == 0 else { throw NetworkFault.unreachable }
        return (socket, port)
    }

    /// Calls the work whenever something has come, for as long as the camera exists.
    private func run(on socket: Int32, _ work: @escaping @Sendable (SimulatedWirelessCamera) -> Void) {
        Thread.detachNewThread { [weak self] in
            while self != nil {
                if (try? NetworkChannel.wait(for: socket, Int16(POLLIN), within: .milliseconds(200))) == true, let self { work(self) }
            }
            _ = NetworkChannel.closeSocket(socket)
        }
    }

    private func accept(_ door: Int32, _ serve: @escaping @Sendable (SimulatedWirelessCamera, NetworkChannel) -> Void) {
        #if canImport(Darwin)
        let socket = Darwin.accept(door, nil, nil)
        #else
        let socket = Glibc.accept(door, nil, nil)
        #endif
        guard socket >= 0 else { return }
        let channel = NetworkChannel(taking: socket)
        guard !change({ $0.isAway }) else { return channel.close() }
        change { $0.channels[ObjectIdentifier(channel)] = channel }
        Thread.detachNewThread { [self] in
            serve(self, channel)
            channel.close()
            change { $0.channels[ObjectIdentifier(channel)] = nil }
        }
    }
}
