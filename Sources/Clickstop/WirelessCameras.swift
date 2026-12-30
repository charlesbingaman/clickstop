import Cameras
import CameraSimulator
import CanonPTP
import Foundation
import Network
import Wireless
import Words

/// Connects cameras over Wi-Fi. It tells the shooting model the same things as the finder on USB does, so that live view,
/// settings, copying and everything else do not know the difference.
@MainActor
final class WirelessCameras: ObservableObject {
    static let window = "wireless"

    enum Stage: Equatable {
        /// It answers and waits for a computer.
        case ready
        case calling
        /// Someone has to press OK on the camera.
        case asking
        case connected
        /// The last photos are copied before the connection ends.
        case ending
        /// It is known and does not answer. It connects by itself when it is back.
        case away
        /// It was set up for Canon's phone app.
        case waitsForPhone
        /// - Parameter canPass: the same can go well a moment later, without anyone doing anything.
        case failed(String, canPass: Bool)

        /// Whether only its answers keep it in the list.
        fileprivate var isFleeting: Bool { switch self { case .ready, .waitsForPhone, .failed: true; default: false } }
    }

    struct Camera: Identifiable, Equatable {
        /// Its serial number, or its address if it did not give one.
        let id: String
        /// As on screen. The same as over the cable, by which photos that still wait are known.
        var name: CameraID
        var address: CameraAddress
        var stage: Stage
    }

    /// A camera that someone has let this Mac into.
    private struct Known: Codable { let id: String, name: CameraID; var host: String }

    private final class Link {
        var transport: WirelessTransport?
        var task: Task<Void, Never>?
    }

    @Published private(set) var cameras: [Camera] = []
    /// macOS keeps the app from looking on the network.
    @Published private(set) var isDenied = false
    /// Whether an address that was typed in is being tried.
    @Published private(set) var isTryingAddress = false
    @Published private(set) var addressProblem: String?

    var onStatus: ((CameraID, String) -> Void)?
    var onConnect: ((CameraID, CameraDriver) -> Void)?
    /// It was given up on purpose while it was away.
    var onDisconnect: ((CameraID) -> Void)?
    /// Whether the camera has said nothing for a moment.
    var onSilence: ((CameraID, Bool) -> Void)?
    /// Ends the work with a camera that is connected.
    var end: ((CameraID) async -> Void)?
    var isOnCable: ((CameraID) -> Bool)?

    /// Stands in for all cameras on the network.
    private var demo: SimulatedWirelessCamera?
    private var links: [String: Link] = [:]
    /// Disconnected by hand, so they do not connect by themselves until they are asked to.
    private var resting: Set<String> = []
    private var known: [Known] = [] {
        didSet { Storage.defaults.set(try? JSONEncoder().encode(known), forKey: "wirelessCameras") }
    }
    private var searcher: Task<Void, Never>?
    private var browser: NWBrowser?
    private var isShown = false

    /// The camera asks once for each of these, so it stays the same.
    private let identity: WirelessIdentity = {
        let saved = Storage.defaults.data(forKey: "wirelessID"), id = saved?.count == 16 ? saved! : WirelessIdentity.newID()
        if id != saved { Storage.defaults.set(id, forKey: "wirelessID") }
        return WirelessIdentity(id: id, name: "Clickstop")
    }()

    // MARK: Looking

    /// Nothing is searched for on the network before someone wants Wi-Fi: macOS asks for permission at the first search.
    func start(with demo: SimulatedWirelessCamera? = nil) {
        self.demo = demo
        known = Storage.defaults.data(forKey: "wirelessCameras").flatMap { try? JSONDecoder().decode([Known].self, from: $0) } ?? []
        cameras = known.map { Camera(id: $0.id, name: $0.name, address: address($0.host), stage: .away) }
        search()
    }

    /// The window of this name is open.
    func show(_ isShown: Bool) {
        self.isShown = isShown
        addressProblem = nil
        guard isShown else { return }
        // Not after the long pause between two searches.
        searcher?.cancel()
        searcher = nil
        search()
    }

    func lookAgain() {
        resting = []
        search()
    }

    private func address(_ host: String) -> CameraAddress { demo?.address ?? CameraAddress(host: host) }

    private var hasReason: Bool { isShown || known.contains { links[$0.id] == nil && !resting.contains($0.id) } }

    private func search() {
        guard searcher == nil, hasReason else { return }
        browse()
        searcher = Task { [weak self] in
            var missed: [String: Int] = [:]
            while let self, !Task.isCancelled, self.hasReason {
                var near: Set<String> = []
                for await camera in NetworkSearch.cameras(at: self.demo?.address, for: .seconds(3)) {
                    near.insert(camera.id)
                    self.found(camera)
                }
                guard !Task.isCancelled else { return }
                // An answer can get lost, so one is not enough to say that it has gone.
                for camera in self.cameras where camera.stage.isFleeting {
                    missed[camera.id] = near.contains(camera.id) ? 0 : missed[camera.id, default: 0] + 1
                    if missed[camera.id]! > 2 { self.gone(camera.id) }
                }
                try? await Task.sleep(for: .seconds(self.isShown ? 1 : 8))
            }
            if !Task.isCancelled { self?.searcher = nil }
        }
    }

    private func found(_ camera: NetworkCamera) {
        if camera.waitsForPhone {
            if isShown, links[camera.id] == nil { put(camera, .waitsForPhone) }
            return
        }
        // It was first reached by its address alone.
        if let index = known.firstIndex(where: { $0.id == camera.address.host }), camera.id != camera.address.host, links[known[index].id] == nil {
            let old = known[index]
            cameras.removeAll { $0.id == old.id }
            known[index] = Known(id: camera.id, name: old.name, host: old.host)
        }
        // A task that connects it or looks for it knows best how things stand.
        guard links[camera.id] == nil else { return }
        let connects = isKnown(camera.id) && !resting.contains(camera.id)
        // The reason why it did not work stays until someone tries again.
        if case .failed(_, let canPass)? = self[camera.id]?.stage, !canPass || !connects { return }
        put(camera, .ready)
        if connects, isOnCable?(self[camera.id]!.name) != true { connect(camera.id) }
    }

    private func put(_ camera: NetworkCamera, _ stage: Stage) {
        if let index = cameras.firstIndex(where: { $0.id == camera.id }) {
            let new = Camera(id: camera.id, name: cameras[index].name, address: camera.address, stage: stage)
            if new != cameras[index] { cameras[index] = new }
        } else {
            cameras.append(Camera(id: camera.id, name: name(for: camera), address: camera.address, stage: stage))
        }
    }

    /// Two bodies of one model must not take each other's photos.
    private func name(for camera: NetworkCamera) -> CameraID {
        if let known = known.first(where: { $0.id == camera.id }) { return known.name }
        let taken = Set(known.map(\.name) + cameras.map(\.name)), name = NetworkCamera.fullName(camera.model)
        var id = name, number = 2
        while taken.contains(id) {
            id = "\(name) (\(number))"
            number += 1
        }
        return id
    }

    private func gone(_ id: String) {
        if isKnown(id) { change(id) { $0.stage = .away } } else { cameras.removeAll { $0.id == id } }
    }

    subscript(_ id: String) -> Camera? { cameras.first { $0.id == id } }

    private func change(_ id: String, _ body: (inout Camera) -> Void) {
        guard let index = cameras.firstIndex(where: { $0.id == id }) else { return }
        var camera = cameras[index]
        body(&camera)
        if camera != cameras[index] { cameras[index] = camera }
    }

    // MARK: Connecting

    /// Connects a camera that answers. The first time, someone has to agree on the camera.
    func connect(_ id: String) {
        guard let camera = self[id], links[id] == nil else { return }
        guard isOnCable?(camera.name) != true else {
            return change(id) { $0.stage = .failed(loc("It is connected by cable. Unplug the cable first: the camera uses either one or the other."), canPass: false) }
        }
        resting.remove(id)
        let link = Link()
        links[id] = link
        change(id) { $0.stage = .calling }
        onStatus?(camera.name, loc("Connecting to \(camera.name) over Wi-Fi…"))
        link.task = Task {
            do {
                welcome(try await call(id, at: camera.address, patience: .seconds(120)), id, link)
            } catch {
                guard links[id] === link else { return }
                links[id] = nil
                change(id) { $0.stage = .failed(error.localizedDescription, canPass: Self.canPass(error)) }
                onStatus?(camera.name, error.localizedDescription)
                search()
            }
        }
    }

    private func call(_ id: String, at address: CameraAddress, patience: Duration) async throws -> WirelessTransport {
        try await WirelessTransport.connect(to: address, as: identity, patience: patience) { [weak self] in
            Task { @MainActor in
                guard let self, let camera = self[id], self.links[id]?.transport == nil, self.links[id] != nil else { return }
                self.change(id) { $0.stage = .asking }
                self.onStatus?(camera.name, loc("If the camera asks, choose OK on its screen."))
            }
        }
    }

    private func welcome(_ transport: WirelessTransport, _ id: String, _ link: Link) {
        guard links[id] === link, var camera = self[id], !Task.isCancelled else { return transport.close() }
        if !isKnown(id), id == camera.address.host, !transport.model.isEmpty {
            // Only now it has said what it is.
            camera.name = name(for: NetworkCamera(address: camera.address, model: transport.model, serial: nil))
            change(id) { $0.name = camera.name }
        }
        link.transport = transport
        link.task = nil
        if let index = known.firstIndex(where: { $0.id == id }) {
            known[index].host = transport.address.host
        } else {
            known.append(Known(id: id, name: camera.name, host: transport.address.host))
        }
        change(id) { $0.stage = .connected }
        transport.onSilence = { [weak self, name = camera.name] isSilent in Task { @MainActor in self?.onSilence?(name, isSilent) } }
        onConnect?(camera.name, CameraDriver(brand: .canon, transport: transport, isDemo: demo != nil))
    }

    private static func canPass(_ error: any Error) -> Bool {
        switch error as? NetworkFault {
        case .declined, .waitsForPhone, .unreadable: false
        default: true
        }
    }

    /// Makes a lost connection again, for as long as it takes: whoever walks out of reach comes back.
    /// - Returns: false if the camera was not connected here.
    func reopen(_ name: CameraID?, after delay: TimeInterval) -> Bool {
        guard let camera = cameras.first(where: { $0.name == name }), let link = links[camera.id] else { return false }
        let id = camera.id
        link.transport?.close()
        link.transport = nil
        link.task?.cancel()
        change(id) { $0.stage = .away }
        link.task = Task {
            try? await Task.sleep(for: .seconds(delay))
            var round = 0
            while !Task.isCancelled, links[id] === link {
                do {
                    return welcome(try await call(id, at: await place(of: id), patience: .seconds(60)), id, link)
                } catch {
                    guard !Task.isCancelled, links[id] === link else { return }
                    guard Self.canPass(error) else {
                        links[id] = nil
                        resting.insert(id)
                        change(id) { $0.stage = .failed(error.localizedDescription, canPass: false) }
                        onStatus?(camera.name, error.localizedDescription)
                        return
                    }
                    change(id) { $0.stage = .away }
                }
                round += 1
                onStatus?(camera.name, Self.outOfReach)
                try? await Task.sleep(for: .seconds(min(2 * round, 6)))
            }
        }
        return true
    }

    static let outOfReach = loc("The camera does not answer over Wi-Fi. You can go on shooting onto the card. Clickstop connects again when it is back, and copies those photos then.")

    /// The network can have given it another address meanwhile.
    private func place(of id: String) async -> CameraAddress {
        for await camera in NetworkSearch.cameras(at: demo?.address, for: .seconds(3)) where camera.id == id && !camera.waitsForPhone {
            change(id) { $0.address = camera.address }
            return camera.address
        }
        return self[id]?.address ?? address("")
    }

    /// For a network that keeps the camera's answers from the Mac.
    func connect(toHost text: String) {
        let host = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !isTryingAddress else { return }
        (isTryingAddress, addressProblem) = (true, nil)
        Task {
            defer { isTryingAddress = false }
            let place = address(host)
            var camera = NetworkCamera(address: place, model: "Canon camera", serial: nil)
            for await found in NetworkSearch.cameras(at: place, for: .seconds(3)) {
                camera = found
                break
            }
            guard !camera.waitsForPhone else { return addressProblem = NetworkFault.waitsForPhone.localizedDescription }
            guard links[camera.id] == nil else { return }
            put(camera, .ready)
            connect(camera.id)
            await links[camera.id]?.task?.value
            if case .failed(let reason, _)? = self[camera.id]?.stage {
                addressProblem = reason
                // It never answered, so there is nothing to show in the list.
                if camera.serial == nil { cameras.removeAll { $0.id == camera.id } }
            }
        }
    }

    // MARK: Ending

    /// Stops connecting, or ends a connection after the photos on their way.
    func disconnect(_ id: String) {
        guard let camera = self[id] else { return }
        resting.insert(id)
        guard let link = links[id], camera.stage != .ending else { return }
        link.task?.cancel()
        if link.transport == nil {
            links[id] = nil
            let wasConnected = camera.stage == .away
            change(id) { $0.stage = wasConnected ? .away : .ready }
            if wasConnected { onDisconnect?(camera.name) } else { onStatus?(camera.name, loc("Looking for the camera…")) }
            return
        }
        change(id) { $0.stage = .ending }
        Task {
            await end?(camera.name)
            guard links[id] === link else { return }
            links[id] = nil
            if let task = link.task {
                // The connection was lost while the last photos were copied.
                task.cancel()
                onDisconnect?(camera.name)
            }
            change(id) { $0.stage = .ready }
            search()
        }
    }

    /// It does not connect by itself until `lookAgain`.
    func rest(_ name: CameraID) {
        if let camera = cameras.first(where: { $0.name == name }) { disconnect(camera.id) }
    }

    /// The camera has to be asked again after this.
    func forget(_ id: String) {
        disconnect(id)
        known.removeAll { $0.id == id }
        if self[id]?.stage == .away { cameras.removeAll { $0.id == id } }
    }

    /// Leaves the camera to someone else, such as the cable. A connection that still works is not cut here.
    func release(_ name: CameraID?) {
        guard let camera = cameras.first(where: { $0.name == name }), let link = links[camera.id] else { return }
        link.task?.cancel()
        links[camera.id] = nil
        change(camera.id) { $0.stage = .away }
        search()
    }

    func isConnected(_ name: CameraID) -> Bool { cameras.contains { $0.name == name && links[$0.id] != nil } }
    func isKnown(_ id: String) -> Bool { known.contains { $0.id == id } }
    /// Whether it connects only when it is asked to.
    func isResting(_ id: String) -> Bool { resting.contains(id) }

    /// Whether a camera is on its way in, so that nobody has to be told how to begin.
    var isConnecting: Bool { cameras.contains { $0.stage == .calling || $0.stage == .asking } }

    func stop() {
        searcher?.cancel()
        browser?.cancel()
        for link in links.values {
            link.task?.cancel()
            link.transport?.close()
        }
        links = [:]
    }

    // MARK: Bonjour

    /// The second way to find a camera, for when a firewall holds back the answers to the first. macOS also says here
    /// whether the app may look on the network at all.
    private func browse() {
        guard browser == nil, demo == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: "_ptp._tcp", domain: nil), using: .udp)
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                // kDNSServiceErr_PolicyDenied
                case .waiting(.dns(-65570)), .failed(.dns(-65570)): self?.isDenied = true
                case .ready: self?.isDenied = false
                default: break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            for result in results { Task { @MainActor in self?.resolve(result.endpoint) } }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private func resolve(_ service: NWEndpoint) {
        guard case .service(let name, _, _, _) = service else { return }
        // Opening it finds the address. Nothing is sent.
        let settings = NWParameters.udp
        (settings.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: service, using: settings)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if case .hostPort(.ipv4(let host), _)? = connection.currentPath?.remoteEndpoint {
                    // It can come with the name of the network interface.
                    let host = String("\(host)".prefix { $0 != "%" })
                    Task { @MainActor in await self?.look(at: host, calledBy: name) }
                }
                connection.cancel()
            case .waiting, .failed: connection.cancel()
            default: break
            }
        }
        connection.start(queue: .main)
    }

    /// Printers and scanners never use this service, but other makers' cameras do.
    private func look(at host: String, calledBy name: String) async {
        guard !cameras.contains(where: { $0.address.host == host && $0.stage != .away }) else { return }
        for await camera in NetworkSearch.cameras(at: address(host), for: .seconds(2)) { return found(camera) }
        if name.localizedCaseInsensitiveContains("EOS") { found(NetworkCamera(address: address(host), model: name, serial: nil)) }
    }
}
