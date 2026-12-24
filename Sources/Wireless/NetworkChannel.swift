import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// One TCP connection. Its calls wait until they are done, so they belong on a queue of their own. `close` ends a call that waits.
package final class NetworkChannel: @unchecked Sendable {
    private let socket: Int32
    private let lock = NSLock()
    private var isClosed = false
    /// Told when nothing has come for a moment in the middle of reading, and when it goes on. Set before the first use.
    package var onPause: ((Bool) -> Void)?
    /// Longer than any pause of a good connection.
    package static let notice = Duration.milliseconds(1500)

    /// - Parameter host: an address such as 192.168.1.20, or a name.
    package init(to host: String, port: UInt16, within limit: Duration) throws {
        // From here on everything is set, so if the connection fails, deinit runs too and closes it.
        socket = try Self.open(SOCK_STREAM)
        var address = try Self.address(of: host, port: port)
        guard Self.withAddress(&address, { connect(socket, $0, $1) }) != 0 else { return }
        guard errno == EINPROGRESS else { throw NetworkFault(errno) }
        guard try Self.wait(for: socket, Int16(POLLOUT), within: limit) else { throw NetworkFault.timedOut }
        var fault: Int32 = 0, size = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(socket, SOL_SOCKET, SO_ERROR, &fault, &size)
        if fault != 0 { throw NetworkFault(fault) }
    }

    /// Takes over a connection that came in.
    package init(taking socket: Int32) {
        self.socket = socket
        Self.prepare(socket)
    }

    /// The number can belong to another file as soon as it is closed, so that waits until no call uses it any more.
    deinit { Self.closeSocket(socket) }

    package func close() {
        lock.withLock {
            guard !isClosed else { return }
            isClosed = true
            shutdown(socket, Int32(SHUT_RDWR))
        }
    }

    package func write(_ data: Data, within limit: Duration) throws {
        try data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                #if canImport(Darwin)
                let count = Darwin.send(socket, bytes.baseAddress! + sent, bytes.count - sent, 0)
                #else
                let count = Glibc.send(socket, bytes.baseAddress! + sent, bytes.count - sent, Int32(MSG_NOSIGNAL))
                #endif
                if count > 0 { sent += count; continue }
                try again(Int16(POLLOUT), within: limit)
            }
        }
    }

    /// Fills the buffer. The limit is for each pause and not for the whole, because a slow connection is still one.
    package func read(into buffer: UnsafeMutableRawBufferPointer, within limit: Duration) throws {
        var filled = 0
        while filled < buffer.count {
            let count = recv(socket, buffer.baseAddress! + filled, buffer.count - filled, 0)
            if count > 0 { filled += count; continue }
            if count == 0 { throw NetworkFault.closed }
            try again(Int16(POLLIN), within: limit)
        }
    }

    package func read(_ count: Int, within limit: Duration) throws -> Data {
        var data = Data(count: count)
        if count > 0 { try data.withUnsafeMutableBytes { try read(into: $0, within: limit) } }
        return data
    }

    /// What has come so far, or nothing at the end of the connection.
    package func readSome(within limit: Duration) throws -> Data {
        guard try waitForData(within: limit) else { throw NetworkFault.timedOut }
        var data = Data(count: 1 << 16)
        let count = data.withUnsafeMutableBytes { recv(socket, $0.baseAddress!, $0.count, 0) }
        if count < 0 { throw NetworkFault(errno) }
        return data.prefix(count)
    }

    /// - Parameter limit: nil waits for as long as the connection lasts.
    /// - Returns: false if nothing came in time.
    package func waitForData(within limit: Duration?) throws -> Bool { try Self.wait(for: socket, Int16(POLLIN), within: limit) }

    /// After a call that could not go on: waits until it can, or says why it never will.
    private func again(_ event: Int16, within limit: Duration) throws {
        let code = errno
        if code == EINTR { return }
        guard code == EAGAIN || code == EWOULDBLOCK else { throw NetworkFault(code) }
        if let onPause, limit > Self.notice {
            if try Self.wait(for: socket, event, within: Self.notice) { return }
            onPause(true)
            guard try Self.wait(for: socket, event, within: limit - Self.notice) else { throw NetworkFault.timedOut }
            onPause(false)
        } else {
            guard try Self.wait(for: socket, event, within: limit) else { throw NetworkFault.timedOut }
        }
    }

    // MARK: Sockets

    #if canImport(Darwin)
    package static let datagram = SOCK_DGRAM
    private static func end(_ socket: Int32) -> Int32 { Darwin.close(socket) }
    package static func open(_ type: Int32) throws -> Int32 { try made(Darwin.socket(AF_INET, type, 0)) }
    #else
    package static let datagram = SOCK_DGRAM
    private static func end(_ socket: Int32) -> Int32 { Glibc.close(socket) }
    package static func open(_ type: __socket_type) throws -> Int32 { try made(Glibc.socket(AF_INET, Int32(type.rawValue), 0)) }
    #endif

    /// Each one only once: by the second time, its number can belong to another file, such as a photo that is being saved.
    package static func closeSocket(_ socket: Int32) {
        let isOpen = end(socket) == 0 || errno != EBADF
        assert(isOpen, "A connection was closed twice")
    }

    private static func made(_ socket: Int32) throws -> Int32 {
        guard socket >= 0 else { throw NetworkFault(errno) }
        prepare(socket)
        return socket
    }

    private static func prepare(_ socket: Int32) {
        _ = fcntl(socket, F_SETFL, fcntl(socket, F_GETFL, 0) | O_NONBLOCK)
        // Other programs that the app starts must not hold the connection open.
        _ = fcntl(socket, F_SETFD, FD_CLOEXEC)
        var yes: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        // Commands are short and wait for their answer, so none may be held back to be sent with the next.
        setsockopt(socket, Int32(IPPROTO_TCP), TCP_NODELAY, &yes, size)
        #if canImport(Darwin)
        // Writing to a connection that is gone must not end the app.
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &yes, size)
        #endif
    }

    package static func address(of host: String, port: UInt16) throws -> sockaddr_in {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list?.pointee.ai_addr else { throw NetworkFault.unreachable }
        defer { freeaddrinfo(list) }
        var address = first.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        address.sin_port = port.bigEndian
        return address
    }

    package static func withAddress<Result>(_ address: inout sockaddr_in, _ body: (UnsafeMutablePointer<sockaddr>, socklen_t) -> Result) -> Result {
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }

    package static func wait(for socket: Int32, _ event: Int16, within limit: Duration?) throws -> Bool {
        let end = limit.map { ContinuousClock.now + $0 }
        while true {
            let left = end.map { max(0, Int32(clamping: Int((($0 - .now) / .milliseconds(1)).rounded(.up)))) } ?? -1
            var item = pollfd(fd: socket, events: event, revents: 0)
            let count = poll(&item, 1, left)
            if count > 0 { return true }
            if count == 0 { return false }
            guard errno == EINTR else { throw NetworkFault(errno) }
        }
    }
}
