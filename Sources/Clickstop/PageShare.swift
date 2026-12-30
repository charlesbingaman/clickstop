import AppKit
import ClientPage
import CoreImage.CIFilterBuiltins
import Network
import SwiftUI
import Words

/// Gives a page to browsers on the same network, for as long as it is on. A code lets them in.
@MainActor
final class PageShare: ObservableObject {
    @Published private(set) var address: URL?
    /// What someone types who cannot scan the code.
    @Published private(set) var shortAddress = ""
    @Published private(set) var guests = PageGuests()
    @Published private(set) var problem: String?
    @Published private var listener: NWListener? { didSet { if isOn != (oldValue != nil) { onChange?() } } }
    var onChange: (() -> Void)?
    private var shortListener: NWListener?
    private var page: LockedPage?
    private(set) var isOneTime = true
    /// For checks on one Mac, without opening it to the network.
    var isLocal = Sandbox.arguments.contains("--client-page-local")
    private let port: NWEndpoint.Port, shortPort: NWEndpoint.Port?

    /// - Parameter shortPort: a second one that a browser needs no number for. The page works without it.
    init(port: NWEndpoint.Port, shortPort: NWEndpoint.Port? = nil) { (self.port, self.shortPort) = (port, shortPort) }

    var isOn: Bool { listener != nil }

    /// Opens the page and lets the browser in. The code stands behind the #, a part that browsers never send.
    var link: URL? {
        guard let address, let ticket = guests.invitation?.ticket else { return nil }
        return URL(string: "\(address.absoluteString)#\(ticket)")
    }

    /// - Parameter isOneTime: each code lets in one device only.
    func start(_ server: any PageServer, isOneTime: Bool) {
        guard listener == nil else { return }
        problem = nil
        let page = LockedPage(server, isOneTime: isOneTime)
        self.page = page
        self.isOneTime = isOneTime
        Task { [weak self] in
            await page.watch { [weak self] guests in
                Task { @MainActor in if let self, self.page === page { self.guests = guests } }
            }
        }
        // The same port each time where it is free, so that a firewall rule stays valid.
        listen(for: page, on: port)
    }

    func invite() { change { await $0.invite() } }
    func cancelInvitation() { change { await $0.close() } }
    func remove(_ guest: PageGuest) { change { await $0.remove(guest.id) } }

    private func change(_ body: @escaping (LockedPage) async -> Void) {
        guard let page else { return }
        Task { await body(page) }
    }

    private func listen(for page: LockedPage, on port: NWEndpoint.Port) {
        let settings = NWParameters.tcp
        // The kind of interface alone would leave the port open on every address.
        if isLocal { settings.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port) }
        do {
            let listener = try isLocal ? NWListener(using: settings) : NWListener(using: settings, on: port), visitors = PageVisitors()
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                Task { @MainActor in
                    // Not from one that was stopped a moment ago.
                    guard let self, let listener, self.listener === listener else { return }
                    self.changed(to: state, page, on: port)
                }
            }
            listener.newConnectionHandler = { visitors.admit($0, to: page) }
            listener.start(queue: .global(qos: .userInitiated))
            self.listener = listener
            if !isLocal { listenShortly(for: page, visitors) }
        } catch {
            stop()
            problem = loc("The page could not be shared. \(error.localizedDescription)")
        }
    }

    /// Another program may have this port, such as a web server. Then the address is shown with its number.
    private func listenShortly(for page: LockedPage, _ visitors: PageVisitors) {
        shortListener?.cancel()
        shortListener = nil
        guard let shortPort, let listener = try? NWListener(using: .tcp, on: shortPort) else { return }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor in
                guard let self, let listener, self.shortListener === listener else { return }
                switch state {
                case .ready: self.nameAddress()
                case .failed, .cancelled:
                    self.shortListener = nil
                    self.nameAddress()
                default: break
                }
            }
        }
        listener.newConnectionHandler = { visitors.admit($0, to: page) }
        listener.start(queue: .global(qos: .userInitiated))
        shortListener = listener
    }

    private func nameAddress() {
        guard let host = address?.host, let port = address?.port else { return shortAddress = "" }
        shortAddress = shortListener?.state == .ready ? host : "\(host):\(port)"
    }

    private func changed(to state: NWListener.State, _ page: LockedPage, on wanted: NWEndpoint.Port) {
        switch state {
        case .ready:
            guard let port = listener?.port, let host = isLocal ? "127.0.0.1" : Self.networkAddress() else {
                stop()
                problem = loc("This Mac is not on a network. Join the studio Wi-Fi first.")
                return
            }
            address = URL(string: "http://\(host):\(port.rawValue)/")
            nameAddress()
        case .failed(let error):
            listener?.cancel()
            // Another app has the port, such as a second Clickstop. That shows only here, not when the listener is made.
            if case .posix(.EADDRINUSE) = error, wanted != .any { return listen(for: page, on: .any) }
            stop()
            problem = loc("The page is no longer shared. \(error.localizedDescription)")
        default: break
        }
    }

    /// Everyone is out at once. The next time there is another code, and another key.
    func stop() {
        listener?.cancel()
        shortListener?.cancel()
        listener = nil
        (shortListener, page, address) = (nil, nil, nil)
        (shortAddress, guests) = ("", PageGuests())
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

/// Counts the open connections. A stranger who opens one after another must not use up those that the app needs for photos.
private final class PageVisitors: @unchecked Sendable {
    private static let limit = 96, limitEach = 24
    private let lock = NSLock()
    private var open: [String: Int] = [:]

    func admit(_ connection: NWConnection, to page: LockedPage) {
        let host = if case .hostPort(let host, _) = connection.endpoint { "\(host)" } else { "" }
        let isFine = lock.withLock {
            guard open.values.reduce(0, +) < Self.limit, open[host, default: 0] < Self.limitEach else { return false }
            open[host, default: 0] += 1
            return true
        }
        guard isFine else { return connection.cancel() }
        connection.stateUpdateHandler = { [self] state in
            switch state {
            case .failed: connection.cancel()
            case .cancelled:
                connection.stateUpdateHandler = nil
                lock.withLock { open[host] = open[host].flatMap { $0 > 1 ? $0 - 1 : nil } }
            default: break
            }
        }
        PageConnection(connection, page).start()
    }
}

/// One question from a browser and its answer. It keeps itself alive until then.
private final class PageConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let page: LockedPage
    /// Used on the connection's own queue only.
    private var received = Data()

    init(_ connection: NWConnection, _ page: LockedPage) {
        self.connection = connection
        self.page = page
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
            case .whole(let request): Task { self.send(await self.page.answer(request)) }
            }
        }
    }

    private func send(_ reply: PageReply) {
        connection.send(content: reply.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })
    }
}

/// The switch, who is in, and the code that lets in the next one.
struct PageShareRows: View {
    @ObservedObject var page: PageShare
    let title: String
    let share: () -> Void

    var body: some View {
        Toggle(title, isOn: Binding(get: { page.isOn }, set: { $0 ? share() : page.stop() }))
        if page.address != nil {
            ForEach(page.guests.isIn) { guest in
                HStack {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(guest.name)
                            Text(loc("Connected since \(guest.since.formatted(date: .omitted, time: .shortened))")).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: PageGuest.symbol(for: guest.name))
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button("Remove") { page.remove(guest) }.accessibilityLabel(loc("Remove \(guest.name)"))
                }
            }
            if let invitation = page.guests.invitation, let link = page.link {
                PageInvitationRow(invitation: invitation, link: link, address: page.shortAddress, invite: page.invite,
                                  cancel: page.isOneTime && !page.guests.isIn.isEmpty ? { page.cancelInvitation() } : nil)
            } else {
                Button("Connect Another Device", action: page.invite)
            }
        }
        if let problem = page.problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert) }
    }
}

private struct PageInvitationRow: View {
    let invitation: PageInvitation
    let link: URL
    let address: String
    let invite: () -> Void
    /// Nil where turning the switch off does the same.
    let cancel: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            QRCode(text: link.absoluteString).frame(width: 148, height: 148)
            VStack(alignment: .leading, spacing: 8) {
                Text("Point the device's camera at the code.")
                if let digits = invitation.digits {
                    Text("Or open \(Text(address).fontWeight(.semibold).foregroundColor(.primary)) in its browser and enter this number:").foregroundStyle(.secondary).textSelection(.enabled)
                    Text(digits.prefix(3) + " " + digits.suffix(3)).font(Theme.text(26, .semibold).monospacedDigit()).textSelection(.enabled)
                        .speechSpellsOutCharacters()
                } else {
                    Text("Too many wrong numbers were entered. Scan the code, or make a new one.").foregroundStyle(.secondary)
                }
                HStack {
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.absoluteString, forType: .string)
                    }
                    .help("The link contains the code. Send it only to someone you want to let in.")
                    if invitation.digits == nil { Button("New Code", action: invite) }
                    if let cancel { Button("Cancel", action: cancel) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension PageGuest {
    /// By the kinds that the page tells apart.
    static func symbol(for name: String) -> String {
        if name.hasPrefix("iPhone") { return "iphone" }
        if name.hasPrefix("iPad") { return "ipad" }
        if name.hasPrefix("Android phone") { return "candybarphone" }
        if name.hasPrefix("Android tablet") { return "rectangle.portrait" }
        return name.hasPrefix("Mac") || name.hasPrefix("Windows") ? "laptopcomputer" : "globe"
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
