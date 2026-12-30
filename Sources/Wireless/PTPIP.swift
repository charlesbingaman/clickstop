import Cameras
import CanonPTP
import Foundation
import Words

/// How a computer introduces itself to a camera. The camera keeps it after the first "OK", and does not ask again.
public struct WirelessIdentity: Sendable, Equatable {
    /// 16 bytes that stay the same for as long as the app is installed.
    public let id: Data
    /// What the camera shows when it asks.
    public let name: String

    public init(id: Data, name: String) {
        precondition(id.count == 16)
        (self.id, self.name) = (id, name)
    }

    public static func newID() -> Data { withUnsafeBytes(of: UUID().uuid) { Data($0) } }
}

/// The packets that carry PTP over a network, as in the standard CIPA DC-X005. Each begins with its length and its kind.
package enum PTPIP {
    /// A live view picture, a part of a photo or a list of a folder are all far smaller.
    static let largestReply = 1 << 28

    package enum Kind: UInt32 {
        case hello = 1, welcome, eventHello, eventWelcome, refusal, request, response, event, dataStart, data, cancel, dataEnd, ping, pong
    }

    package static func packet(_ kind: Kind, _ body: Data = Data()) -> Data {
        var data = Data(capacity: 8 + body.count)
        data.append(le: UInt32(8 + body.count))
        data.append(le: kind.rawValue)
        data.append(body)
        return data
    }

    static func hello(from computer: WirelessIdentity) -> Data {
        var body = computer.id
        for unit in Array(computer.name.utf16) + [0] { body.append(le: unit) }
        // Version 1.0 of the standard.
        body.append(le: UInt32(0x0001_0000))
        return packet(.hello, body)
    }

    static func eventHello(connection: UInt32) -> Data {
        var body = Data()
        body.append(le: connection)
        return packet(.eventHello, body)
    }

    /// A command, with what goes to the camera along with it.
    static func request(_ operation: UInt16, _ parameters: [UInt32], transaction: UInt32, payload: Data?) -> Data {
        var body = Data()
        body.append(le: UInt32(payload == nil ? 1 : 2))
        body.append(le: operation)
        body.append(le: transaction)
        parameters.forEach { body.append(le: $0) }
        var data = packet(.request, body)
        guard let payload else { return data }
        var start = Data()
        start.append(le: transaction)
        start.append(le: UInt64(payload.count))
        data.append(packet(.dataStart, start))
        var end = Data()
        end.append(le: transaction)
        end.append(payload)
        data.append(packet(.dataEnd, end))
        return data
    }

    /// A whole short packet. A large one comes in pieces, by its head.
    package static func next(from channel: NetworkChannel, within limit: Duration) throws -> (kind: Kind?, body: Data) {
        let head = try head(from: channel, within: limit)
        guard head.length <= 1 << 16 else { throw NetworkFault.unreadable }
        return (head.kind, try channel.read(head.length, within: limit))
    }

    static func head(from channel: NetworkChannel, within limit: Duration) throws -> (kind: Kind?, length: Int) {
        let reader = ByteReader(try channel.read(8, within: limit))
        guard let length = reader.u32(0), let kind = reader.u32(4), length >= 8, length <= largestReply else { throw NetworkFault.unreadable }
        return (Kind(rawValue: kind), Int(length) - 8)
    }

    /// How the camera introduces itself.
    struct Welcome: Equatable {
        let connection: UInt32
        let id: Data
        let name: String

        init?(_ body: Data) {
            let reader = ByteReader(body)
            guard let connection = reader.u32(0), let id = reader.bytes(4, 16) else { return nil }
            var units: [UInt16] = []
            while let unit = reader.u16(20 + units.count * 2), unit != 0 { units.append(unit) }
            (self.connection, self.id, name) = (connection, Data(id), String(decoding: units, as: UTF16.self))
        }
    }

    struct Response: Equatable {
        let code: UInt16
        let transaction: UInt32
        let parameters: [UInt32]

        init?(_ body: Data) {
            let reader = ByteReader(body)
            guard body.count % 4 == 2, body.count <= 26, let code = reader.u16(0), let transaction = reader.u32(2) else { return nil }
            (self.code, self.transaction) = (code, transaction)
            parameters = stride(from: 6, to: body.count, by: 4).compactMap(reader.u32)
        }
    }
}

/// Why a camera on the network could not be reached.
public enum NetworkFault: Error, Equatable, LocalizedError {
    /// Something is at that address, but it takes no connection.
    case refused
    /// No way leads to that address, or the Mac does not let the app go there.
    case unreachable
    case timedOut
    /// The other side ended the connection.
    case closed
    /// Someone chose Cancel on the camera, or it knows this Mac no more.
    case declined
    /// It is connected to another computer or phone.
    case busy
    /// It is set up for Canon's phone app, which speaks another language.
    case waitsForPhone
    /// What came back is not what a camera says.
    case unreadable
    case other(Int32)

    init(_ code: Int32) {
        self = switch code {
        case ECONNREFUSED: .refused
        case EHOSTUNREACH, ENETUNREACH, EHOSTDOWN, ENETDOWN, EADDRNOTAVAIL: .unreachable
        case ETIMEDOUT: .timedOut
        case ECONNRESET, EPIPE, ENOTCONN, ECONNABORTED: .closed
        default: .other(code)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .refused: loc("The camera is there, but is not waiting for a computer. Choose “Remote control (EOS Utility)” on it.")
        case .unreachable: loc("No camera could be reached at that address. Check that the Mac and the camera are on the same Wi-Fi.")
        case .timedOut: loc("The camera did not answer. Check that it is on, near enough, and on the same Wi-Fi as the Mac.")
        case .closed: loc("The camera ended the connection. Choose “Remote control (EOS Utility)” on it again.")
        case .declined: loc("The camera did not let the Mac in. Choose OK on its screen when it asks. If it does not ask, delete the old connection on the camera and pair again.")
        case .busy: loc("The camera is connected to another computer or phone. End that connection first.")
        case .waitsForPhone: loc("The camera is waiting for a phone. Choose “Remote control (EOS Utility)” on it instead of “Connect to smartphone”.")
        case .unreadable: loc("What answered at that address is not a camera that Clickstop knows.")
        case .other(let code): loc("The network reported a fault: \(String(cString: strerror(code))).")
        }
    }
}
