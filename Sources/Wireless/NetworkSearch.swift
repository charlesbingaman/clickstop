import Cameras
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Where a camera is on the network.
public struct CameraAddress: Sendable, Hashable {
    public let host: String
    /// For the connection itself.
    public let port: UInt16
    /// For the question who is there.
    public let searchPort: UInt16

    public init(host: String, port: UInt16 = 15740, searchPort: UInt16 = 1900) {
        (self.host, self.port, self.searchPort) = (host, port, searchPort)
    }
}

/// A camera that answered on the network and waits for a computer.
public struct NetworkCamera: Sendable, Equatable, Identifiable {
    public let address: CameraAddress
    /// As the camera calls its model, such as Canon EOS R5.
    public let model: String
    public let serial: String?
    /// It was set up for Canon's phone app, not for a computer.
    public let waitsForPhone: Bool

    /// Its serial number stays the same when the network gives it another address.
    public var id: String { serial ?? address.host }

    public init(address: CameraAddress, model: String, serial: String?, waitsForPhone: Bool = false) {
        (self.address, self.model, self.serial, self.waitsForPhone) = (address, model, serial, waitsForPhone)
    }

    /// From the page that a camera has about itself.
    init?(description: String, address: CameraAddress, waitsForPhone: Bool) {
        func field(_ name: String) -> String? {
            guard let start = description.range(of: "<\(name)>"),
                  let end = description.range(of: "</\(name)>", range: start.upperBound..<description.endIndex) else { return nil }
            let text = description[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty || text.count > 100 ? nil : text
        }
        guard field("manufacturer")?.localizedCaseInsensitiveContains("canon") == true,
              let model = field("modelName") ?? field("friendlyName") else { return nil }
        self.init(address: address, model: Self.fullName(model), serial: field("serialNumber"), waitsForPhone: waitsForPhone)
    }

    /// The same name as over the cable, by which photos that still wait are known.
    public static func fullName(_ model: String) -> String { model.hasPrefix("EOS") ? "Canon " + model : model }
}

/// Finds cameras with SSDP, which Canon's cameras answer while they wait for a computer.
public enum NetworkSearch {
    private static let group = "239.255.255.250"
    private static let computerService = "urn:schemas-canon-com:service:ICPO-WFTEOSSystemService:1"
    private static let phoneService = "urn:schemas-canon-com:service:ICPO-SmartPhoneEOSSystemService:1"

    /// Every camera that answers, each once. Ends with the time or with the task that reads it.
    /// - Parameter address: asks only there. Without it, all networks of the Mac are asked.
    public static func cameras(at address: CameraAddress? = nil, for time: Duration) -> AsyncStream<NetworkCamera> {
        AsyncStream { continuation in
            let flag = Flag()
            continuation.onTermination = { _ in flag.raise() }
            DispatchQueue.global(qos: .userInitiated).async {
                search(address, until: .now + time, flag) { continuation.yield($0) }
                continuation.finish()
            }
        }
    }

    private static func search(_ address: CameraAddress?, until end: ContinuousClock.Instant, _ flag: Flag, _ found: (NetworkCamera) -> Void) {
        let sockets = address == nil ? networks().compactMap(socket) : [try? NetworkChannel.open(NetworkChannel.datagram)].compactMap { $0 }
        defer { sockets.forEach { _ = NetworkChannel.closeSocket($0) } }
        guard !sockets.isEmpty, var target = try? NetworkChannel.address(of: address?.host ?? group, port: address?.searchPort ?? 1900) else { return }
        var seen: Set<String> = [], next = ContinuousClock.now, pause = Duration.milliseconds(300)
        while !flag.isRaised, .now < end {
            // Such questions can get lost on the way, so they are asked again, less often each time.
            if .now >= next {
                next = .now + pause
                pause = min(pause * 2, .seconds(3))
                for service in [computerService, phoneService] {
                    let question = Data("M-SEARCH * HTTP/1.1\r\nHOST: \(group):1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: \(service)\r\n\r\n".utf8)
                    for socket in sockets {
                        _ = question.withUnsafeBytes { bytes in
                            NetworkChannel.withAddress(&target) { sendto(socket, bytes.baseAddress!, bytes.count, 0, $0, $1) }
                        }
                    }
                }
            }
            var items = sockets.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            guard poll(&items, nfds_t(items.count), 100) > 0 else { continue }
            for item in items where item.revents != 0 {
                while let (text, host) = answer(from: item.fd) {
                    guard let place = Location(answer: text, from: host), seen.insert(place.key).inserted else { continue }
                    guard let page = page(at: place), let camera = NetworkCamera(
                        description: page, address: CameraAddress(host: host, port: address?.port ?? 15740, searchPort: address?.searchPort ?? 1900),
                        waitsForPhone: place.service.contains("SmartPhone")) else {
                        // It may still be starting up.
                        seen.remove(place.key)
                        continue
                    }
                    found(camera)
                }
            }
        }
    }

    /// Where an answer says that the camera describes itself.
    struct Location: Equatable {
        let host: String
        let port: UInt16
        let path: String
        let service: String
        var key: String { host + service }

        /// - Parameter host: who sent the answer. A page anywhere else is not read, because anyone on the network can answer.
        init?(answer: String, from host: String) {
            var fields: [String: String] = [:]
            for line in answer.split(whereSeparator: \.isNewline) {
                guard let colon = line.firstIndex(of: ":") else { continue }
                fields[line[..<colon].uppercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            guard answer.hasPrefix("HTTP/1.1 200"), let service = fields["ST"], service.contains("schemas-canon-com"),
                  let place = fields["LOCATION"].flatMap(URLComponents.init(string:)), place.scheme == "http", place.host == host,
                  let port = UInt16(exactly: place.port ?? 80) else { return nil }
            (self.host, self.port, self.service) = (host, port, service)
            path = place.percentEncodedPath.isEmpty ? "/" : place.percentEncodedPath
        }
    }

    private static func page(at place: Location) -> String? {
        let limit = Duration.seconds(2)
        guard let channel = try? NetworkChannel(to: place.host, port: place.port, within: limit),
              (try? channel.write(Data("GET \(place.path) HTTP/1.1\r\nHOST: \(place.host):\(place.port)\r\nConnection: close\r\n\r\n".utf8),
                                  within: limit)) != nil else { return nil }
        var data = Data()
        while data.count < 1 << 17, let more = try? channel.readSome(within: limit), !more.isEmpty {
            data.append(more)
            // Some leave the connection open.
            if data.range(of: Data("</root>".utf8)) != nil { break }
        }
        let text = String(decoding: data, as: UTF8.self)
        return text.hasPrefix("HTTP/1.1 200") || text.hasPrefix("HTTP/1.0 200") ? text : nil
    }

    private static func answer(from socket: Int32) -> (text: String, host: String)? {
        var data = Data(count: 4096), sender = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = data.withUnsafeMutableBytes { bytes in
            NetworkChannel.withAddress(&sender) { address, _ in recvfrom(socket, bytes.baseAddress!, bytes.count, 0, address, &size) }
        }
        guard count >= 0 else { return nil }
        return (String(decoding: data.prefix(count), as: UTF8.self), text(sender.sin_addr))
    }

    // MARK: The Mac's networks

    /// A Mac on a cable and on the camera's own Wi-Fi has more than one, and the camera can be on any of them.
    private static func networks() -> [in_addr] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        return sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap { item -> in_addr? in
            guard let item = item?.pointee, let address = item.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET) else { return nil }
            let flags = Int(item.ifa_flags)
            guard flags & Int(IFF_UP) != 0, flags & Int(IFF_MULTICAST) != 0, flags & Int(IFF_LOOPBACK) == 0,
                  flags & Int(IFF_POINTOPOINT) == 0 else { return nil }
            return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        }
    }

    private static func socket(on network: in_addr) -> Int32? {
        guard let socket = try? NetworkChannel.open(NetworkChannel.datagram) else { return nil }
        var network = network, hops: UInt8 = 4
        guard setsockopt(socket, Int32(IPPROTO_IP), IP_MULTICAST_IF, &network, socklen_t(MemoryLayout<in_addr>.size)) == 0 else {
            _ = NetworkChannel.closeSocket(socket)
            return nil
        }
        setsockopt(socket, Int32(IPPROTO_IP), IP_MULTICAST_TTL, &hops, 1)
        return socket
    }

    private static func text(_ address: in_addr) -> String {
        var address = address, text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &address, &text, socklen_t(INET_ADDRSTRLEN))
        return String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isRaised: Bool { lock.withLock { value } }
        func raise() { lock.withLock { value = true } }
    }
}
