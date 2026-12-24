import AppKit
import ClientPage
import CoreImage.CIFilterBuiltins
import Network
import SwiftUI

/// Gives a page to browsers on the same network, for as long as it is on.
@MainActor
final class PageShare: ObservableObject {
    @Published private(set) var address: URL?
    @Published private(set) var problem: String?
    @Published private var listener: NWListener? { didSet { if isOn != (oldValue != nil) { onChange?() } } }
    var onChange: (() -> Void)?
    private let port: NWEndpoint.Port

    init(port: NWEndpoint.Port) { self.port = port }

    var isOn: Bool { listener != nil }

    func start(_ server: any PageServer) {
        guard listener == nil else { return }
        problem = nil
        // The same port each time where it is free, so that a firewall rule stays valid.
        listen(for: server, on: port)
    }

    private func listen(for server: any PageServer, on port: NWEndpoint.Port) {
        let settings = NWParameters.tcp
        // For checks on one Mac, without opening it to the network.
        let isLocal = ProcessInfo.processInfo.arguments.contains("--client-page-local")
        // The kind of interface alone would leave the port open on every address.
        if isLocal { settings.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port) }
        do {
            let listener = try isLocal ? NWListener(using: settings) : NWListener(using: settings, on: port)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                Task { @MainActor in
                    // Not from one that was stopped a moment ago.
                    guard let self, let listener, self.listener === listener else { return }
                    self.changed(to: state, server, on: port, isLocal)
                }
            }
            listener.newConnectionHandler = { PageConnection($0, server).start() }
            listener.start(queue: .global(qos: .userInitiated))
            self.listener = listener
        } catch {
            problem = "The page could not be shared. \(error.localizedDescription)"
        }
    }

    private func changed(to state: NWListener.State, _ server: any PageServer, on wanted: NWEndpoint.Port, _ isLocal: Bool) {
        switch state {
        case .ready:
            guard let port = listener?.port, let host = isLocal ? "127.0.0.1" : Self.networkAddress() else {
                stop()
                problem = "This Mac is not on a network. Join the studio Wi-Fi first."
                return
            }
            address = URL(string: "http://\(host):\(port.rawValue)/\(server.code)/")
        case .failed(let error):
            stop()
            // Another app has the port, such as a second Clickstop. That shows only here, not when the listener is made.
            if case .posix(.EADDRINUSE) = error, wanted != .any { return listen(for: server, on: .any) }
            problem = "The page is no longer shared. \(error.localizedDescription)"
        default: break
        }
    }

    /// The link stops working at once, and the next one has another code.
    func stop() {
        listener?.cancel()
        listener = nil
        address = nil
    }

    /// The Mac's own address on Wi-Fi or a cable.
    private static func networkAddress() -> String? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return nil }
        defer { freeifaddrs(first) }
        var found: [(name: String, host: String)] = []
        var next = first
        while let item = next?.pointee {
            next = item.ifa_next
            guard let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET), item.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found.append((String(cString: item.ifa_name), String(cString: host)))
        }
        return found.filter { $0.name.hasPrefix("en") && !$0.host.hasPrefix("169.254") }.min { $0.name < $1.name }?.host
    }
}

/// One question from a browser and its answer. It keeps itself alive until then.
private final class PageConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let server: any PageServer
    /// Used on the connection's own queue only.
    private var received = Data()

    init(_ connection: NWConnection, _ server: any PageServer) {
        self.connection = connection
        self.server = server
    }

    func start() {
        let queue = DispatchQueue(label: "page")
        connection.start(queue: queue)
        // A browser that says nothing must not hold a connection for ever.
        queue.asyncAfter(deadline: .now() + 20) { [connection] in connection.cancel() }
        read()
    }

    private func read() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [self] data, _, isComplete, error in
            received.append(data ?? Data())
            switch PageRequest.read(received) {
            case .incomplete: if isComplete || error != nil { connection.cancel() } else { read() }
            case .bad: send(.bad)
            case .whole(let request): Task { self.send(await self.server.answer(request)) }
            }
        }
    }

    private func send(_ reply: PageReply) {
        connection.send(content: reply.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })
    }
}

/// The switch, and the code and link that open the page.
struct PageShareRows: View {
    @ObservedObject var page: PageShare
    let title: String
    let share: () -> Void

    var body: some View {
        Toggle(title, isOn: Binding(get: { page.isOn }, set: { $0 ? share() : page.stop() }))
        if let address = page.address {
            HStack(alignment: .top, spacing: 16) {
                QRCode(text: address.absoluteString).frame(width: 132, height: 132)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Point the phone's camera at the code.")
                    Text(address.absoluteString).font(Theme.text(11).monospaced()).textSelection(.enabled).foregroundStyle(.secondary)
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(address.absoluteString, forType: .string)
                    }
                }
            }
        }
        if let problem = page.problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert) }
    }
}

private struct QRCode: View {
    let text: String

    var body: some View {
        if let image {
            Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
                .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement().accessibilityLabel("Code for the phone's camera")
        }
    }

    private var image: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
