import Cameras
import CanonPTP
import Foundation
import Words

/// Carries PTP to a camera over the network, with the standard PTP/IP and without the maker's software.
///
/// The camera has two connections: one for commands with their answers, and one on which it can speak up itself. After any
/// fault both are closed, because the next answer could not be told from the rest of the last one. Nothing is sent twice:
/// a shutter command whose answer got lost must not take a second photo.
public final class WirelessTransport: PTPTransport, @unchecked Sendable {
    public let address: CameraAddress
    /// The camera's name on the network, such as EOSR5_12AB34.
    public private(set) var name = ""
    /// As the camera calls its model, such as Canon EOS R5.
    public private(set) var model = ""
    public private(set) var serial: String?
    /// Told when the camera has said nothing for a moment although it was asked, and when it speaks again.
    public var onSilence: (@Sendable (Bool) -> Void)? {
        get { lock.withLock { silenceHandler } }
        set { lock.withLock { silenceHandler = newValue } }
    }

    public let isWireless = true

    private let commands: NetworkChannel
    private let events: NetworkChannel
    /// One command after the other, in the order they were asked for.
    private let queue = DispatchQueue(label: "app.clickstop.wireless", qos: .userInitiated)
    /// Used on the queue only.
    private var transaction: UInt32 = 0
    private let lock = NSLock()
    private var fault: CameraError?
    private var silenceHandler: (@Sendable (Bool) -> Void)?

    // MARK: Connecting

    /// Asks the camera who it is, connects and opens a session. Canon's cameras let in only a computer that has just asked.
    /// - Parameters:
    ///   - patience: how long someone has to press OK on the camera the first time.
    ///   - onQuestion: the camera did not let the Mac in at once, so it probably asks on its screen.
    public static func connect(to address: CameraAddress, as computer: WirelessIdentity, patience: Duration = .seconds(120),
                               onQuestion: @escaping @Sendable () -> Void = {}) async throws -> WirelessTransport {
        // One that says nothing may still answer to the call itself.
        for await camera in NetworkSearch.cameras(at: address, for: .milliseconds(2500)) {
            if camera.waitsForPhone { throw NetworkFault.waitsForPhone }
            break
        }
        try Task.checkCancellation()
        let calling = Calling()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        do {
                            return try WirelessTransport(address, computer, patience, calling, onQuestion)
                        } catch {
                            throw calling.isCancelled ? CancellationError() : error
                        }
                    })
                }
            }
        } onCancel: { calling.cancel() }
    }

    private init(_ address: CameraAddress, _ computer: WirelessIdentity, _ patience: Duration, _ calling: Calling,
                 _ onQuestion: () -> Void) throws {
        self.address = address
        commands = try NetworkChannel(to: address.host, port: address.port, within: .seconds(5))
        try calling.use(commands)
        try commands.write(PTPIP.hello(from: computer), within: .seconds(5))
        if try !commands.waitForData(within: .milliseconds(1200)) {
            onQuestion()
            guard try commands.waitForData(within: patience) else { throw NetworkFault.timedOut }
        }
        let answer = try PTPIP.next(from: commands, within: .seconds(5))
        guard answer.kind != .refusal else { throw Self.refusal(answer.body) }
        guard answer.kind == .welcome, let welcome = PTPIP.Welcome(answer.body) else { throw NetworkFault.unreadable }
        name = welcome.name

        events = try NetworkChannel(to: address.host, port: address.port, within: .seconds(5))
        try calling.use(events)
        try events.write(PTPIP.eventHello(connection: welcome.connection), within: .seconds(5))
        let second = try PTPIP.next(from: events, within: .seconds(10))
        guard second.kind != .refusal else { throw Self.refusal(second.body) }
        guard second.kind == .eventWelcome else { throw NetworkFault.unreadable }

        // A cable needs neither of these from the app, because macOS has opened the session already. Both have the number 0.
        if let info = DeviceInfo(try exchange(PTPOperation.getDeviceInfo, [], nil, as: 0).data) { (model, serial) = (info.model, info.serial) }
        let opened = try exchange(PTPOperation.openSession, [1], nil, as: 0)
        guard [PTPResponse.ok, PTPResponse.sessionAlreadyOpen].contains(opened.code) else {
            throw CameraError.refused(operation: PTPOperation.openSession, response: opened.code)
        }
        commands.onPause = { [weak self] in self?.onSilence?($0) }
        listen()
    }

    deinit { close() }

    private static func refusal(_ body: Data) -> NetworkFault {
        // 1 is "not this computer", 2 is "not now", and 3 gives no reason.
        body.first == 2 ? .busy : .declined
    }

    // MARK: Commands

    public func send(_ operation: UInt16, _ parameters: [UInt32], payload: Data?) async throws -> PTPReply {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                continuation.resume(with: Result { try perform(operation, parameters, payload) })
            }
        }
    }

    private func perform(_ operation: UInt16, _ parameters: [UInt32], _ payload: Data?) throws -> PTPReply {
        if let fault = lock.withLock({ fault }) { throw fault }
        transaction = transaction >= 0xFFFF_FFFE ? 1 : transaction + 1
        do {
            return try exchange(operation, parameters, payload, as: transaction)
        } catch {
            throw end(because: error)
        }
    }

    /// How long the camera may think before it begins to answer. Once it answers, only pauses count, so that a large part of a
    /// photo has all the time it needs over a weak connection.
    private static func patience(for operation: UInt16) -> Duration {
        switch operation {
        // Asked all the time and answered at once, so they notice first that the camera is gone. As long as on the cable: a
        // connection that only pauses goes on by itself, but after one that was given up some cameras want to be set up again.
        case CanonOperation.getEvents, CanonOperation.getLiveView, CanonOperation.keepDeviceOn: .seconds(15)
        case PTPOperation.closeSession: .seconds(1)
        // Focusing, a long exposure, or the list of a full card.
        default: .seconds(20)
        }
    }

    private static let longestPause = Duration.seconds(10)

    private func exchange(_ operation: UInt16, _ parameters: [UInt32], _ payload: Data?, as transaction: UInt32) throws -> PTPReply {
        try commands.write(PTPIP.request(operation, parameters, transaction: transaction, payload: payload), within: Self.longestPause)
        try waitForAnswer(to: operation)
        var data = Data(), filled = 0
        /// What the camera has promised. All ones mean that it does not know yet.
        var promised: UInt64?
        while true {
            let head = try PTPIP.head(from: commands, within: Self.longestPause)
            switch head.kind {
            case .dataStart:
                let start = ByteReader(try commands.read(head.length, within: Self.longestPause))
                guard promised == nil, start.u32(0) == transaction, let total = start.u64(4) else { throw NetworkFault.unreadable }
                promised = total
                if total != .max {
                    guard total <= UInt64(PTPIP.largestReply) else { throw NetworkFault.unreadable }
                    data = Data(count: Int(total))
                }
            case .data, .dataEnd:
                guard let promised, head.length >= 4,
                      ByteReader(try commands.read(4, within: Self.longestPause)).u32(0) == transaction else { throw NetworkFault.unreadable }
                let count = head.length - 4
                if promised == .max {
                    guard filled + count <= PTPIP.largestReply else { throw NetworkFault.unreadable }
                    data.count = filled + count
                }
                guard filled + count <= data.count else { throw NetworkFault.unreadable }
                if count > 0 {
                    try data.withUnsafeMutableBytes { try commands.read(into: .init(rebasing: $0[filled..<filled + count]), within: Self.longestPause) }
                }
                filled += count
            case .response:
                guard let response = PTPIP.Response(try commands.read(head.length, within: Self.longestPause)), response.transaction == transaction else {
                    throw NetworkFault.unreadable
                }
                // Half an answer must not pass for a whole one.
                guard filled == data.count else { throw NetworkFault.unreadable }
                return PTPReply(code: response.code, parameters: response.parameters, data: data)
            default:
                // Something of a later standard. It has a length, so it can be passed over.
                _ = try commands.read(head.length, within: Self.longestPause)
            }
        }
    }

    /// Focusing takes its time, but everything else is answered at once unless the connection is weak.
    private func waitForAnswer(to operation: UInt16) throws {
        let patience = Self.patience(for: operation), notice = NetworkChannel.notice
        if try commands.waitForData(within: min(patience, notice)) { return }
        let isSlow = [CanonOperation.releaseOn, CanonOperation.focus, CanonOperation.endBulb, CanonOperation.setRemoteMode].contains(operation)
        let handler = isSlow ? nil : onSilence
        handler?(true)
        guard patience > notice, try commands.waitForData(within: patience - notice) else { throw NetworkFault.timedOut }
        handler?(false)
    }

    // MARK: Ending

    /// Canon's cameras wait to be asked for news, but they close this connection when they are turned off, and may ask whether
    /// the Mac is still there.
    private func listen() {
        let events = events
        Thread.detachNewThread { [weak self] in
            while true {
                do {
                    guard try events.waitForData(within: nil) else { continue }
                    if try PTPIP.next(from: events, within: Self.longestPause).kind == .ping { try events.write(PTPIP.packet(.pong), within: .seconds(5)) }
                } catch {
                    _ = self?.end(because: error)
                    return
                }
            }
        }
    }

    /// Only the first fault counts. What follows comes from closing the connections.
    @discardableResult
    private func end(because error: any Error) -> CameraError {
        let first = lock.withLock {
            let first = fault ?? .linkFailed(Self.words(for: error))
            fault = first
            return first
        }
        commands.close()
        events.close()
        return first
    }

    private static func words(for error: any Error) -> String {
        switch error as? NetworkFault {
        case .closed: loc("The camera ended the Wi-Fi connection. It may have turned itself off.")
        case .timedOut, .unreachable: loc("The camera stopped answering over Wi-Fi. It may be too far away.")
        case .unreadable, nil: loc("The Wi-Fi connection was disturbed and is started again.")
        case .some(let fault): fault.localizedDescription
        }
    }

    /// Ends the connection at once, also under a command that waits.
    public func close() { end(because: NetworkFault.closed) }

    /// Says goodbye first, so that the camera is free for the next connection right away.
    public func end() async {
        _ = try? await send(PTPOperation.closeSession, [], payload: nil)
        close()
    }
}

/// The connections that are being made, so that they can be given up.
private final class Calling: @unchecked Sendable {
    private let lock = NSLock()
    private var channels: [NetworkChannel] = []
    private var hasEnded = false

    var isCancelled: Bool { lock.withLock { hasEnded } }

    func use(_ channel: NetworkChannel) throws {
        try lock.withLock {
            channels.append(channel)
            if hasEnded { throw CancellationError() }
        }
    }

    func cancel() {
        lock.withLock {
            hasEnded = true
            channels.forEach { $0.close() }
        }
    }
}
