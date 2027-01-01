import Cameras
import CanonPTP
import CameraSimulator
import Foundation
import IOKit
import PTP
import SonyPTP
@preconcurrency import ImageCaptureCore
import Words

/// Which maker's language a camera speaks, found by the maker's USB number.
struct CameraBrand {
    let name: String
    let vendorID: Int
    /// The models that were tried with this app, by the names they give themselves. The README has the same list.
    let tried: Set<String>
    /// The ending of its RAW files.
    let raw: String
    /// How to set the camera so that a computer can control it.
    let setup: String
    /// Whether the maker sells more than cameras for USB, such as game controllers and memory sticks.
    var hasOtherDevices = false
    /// - Parameter previous: the lost connection to the same camera, if there was one.
    let connect: (any PTPTransport, _ previous: (any RemoteCamera)?) -> any RemoteCamera

    static let canon = CameraBrand(name: "Canon", vendorID: 0x04A9, tried: Set(CameraModel.canon.filter { $0.support == .tried }.flatMap { [$0.name] + $0.otherNames }.map { "Canon " + $0 }), raw: "CR3",
                                   setup: loc("If its Set-up menu has “Choose USB connection app”, choose “Photo Import/Remote Control”.")) {
        CameraSession(transport: $0, following: $1 as? CameraSession)
    }
    static let sony = CameraBrand(name: "Sony", vendorID: 0x054C, tried: ["ILCE-5100"], raw: "ARW",
                                  setup: loc("Choose “PC Remote” under “USB Connection” in the Setup menu. Newer models have it under Network, as “PC Remote Function”."),
                                  hasOtherDevices: true) {
        SonySession(transport: $0, following: $1 as? SonySession)
    }
#if APPSTORE
    // Sony cameras are not in the App Store build yet.
    static let all = [canon]
#else
    static let all = [canon, sony]
#endif
}

/// A camera that is ready to be connected.
struct CameraDriver {
    let brand: CameraBrand
    let transport: any PTPTransport
    var isDemo = false
    var isWireless: Bool { transport.isWireless }

    func connect(_ previous: (any RemoteCamera)?) -> any RemoteCamera { brand.connect(transport, previous) }

    static func demo(_ camera: SimulatedCamera) -> CameraDriver { CameraDriver(brand: .canon, transport: camera, isDemo: true) }
    static func demo(_ camera: SimulatedSony) -> CameraDriver { CameraDriver(brand: .sony, transport: camera, isDemo: true) }
}

/// Sends PTP commands through macOS's own camera support, so no driver or
/// software of the camera's maker is needed.
final class USBTransport: PTPTransport, @unchecked Sendable {
    private let device: ICCameraDevice
    private let gate = TurnGate()
    private let lock = NSLock()
    private var transaction: UInt32 = 0
    private var isClosed = false

    init(device: ICCameraDevice) {
        self.device = device
    }

    func close() {
        lock.withLock { isClosed = true }
    }

    func send(_ operation: UInt16, _ parameters: [UInt32], payload: Data?) async throws -> PTPReply {
        await gate.enter()
        do {
            let reply = try await exchange(operation, parameters, payload)
            await gate.leave()
            return reply
        } catch {
            await gate.leave()
            throw error
        }
    }

    private func exchange(_ operation: UInt16, _ parameters: [UInt32], _ payload: Data?) async throws -> PTPReply {
        let command: Data = try lock.withLock {
            if isClosed { throw CameraError.disconnected }
            transaction &+= 1
            return PTPContainer.command(operation, transaction: transaction, parameters)
        }
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once(continuation)
            // A focus attempt can legitimately hold the camera for several seconds.
            DispatchQueue.global().asyncAfter(deadline: .now() + 15) {
                once.finish(.failure(CameraError.noReply))
            }
            DispatchQueue.main.async { [device] in
                device.requestSendPTPCommand(command, outData: payload) { first, second, error in
                    if let error { return once.finish(.failure(CameraError.linkFailed(error.localizedDescription))) }
                    // Apple's header and documentation disagree on the order of these
                    // two, so recognise the response by its exact layout.
                    if let response = PTPContainer.response(second) {
                        once.finish(.success(PTPReply(code: response.code, parameters: response.parameters, data: first)))
                    } else if let response = PTPContainer.response(first) {
                        once.finish(.success(PTPReply(code: response.code, parameters: response.parameters, data: second)))
                    } else {
                        once.finish(.failure(CameraError.malformedReply))
                    }
                }
            }
        }
    }
}

/// How the camera is linked to the Mac. A USB 2 cable or hub limits even a USB 3
/// camera, and nothing else tells the photographer.
struct USBLink: Equatable {
    /// The camera's name for itself.
    let product: String?
    /// The name of the speed.
    let name: String
    /// USB 3 or faster.
    let isFast: Bool
    let isBehindHub: Bool

    /// Nil when no such device is found.
    static func camera(from brand: CameraBrand) -> USBLink? {
        devices(from: brand).first { !brand.hasOtherDevices || $0.kinds.contains(.camera) }?.link
    }

    /// Whether something of this maker shows itself as a disk and not as a camera. That is what a camera does until it is set
    /// to be controlled by a computer.
    static func hasDisk(from brand: CameraBrand) -> Bool {
        brand.hasOtherDevices && devices(from: brand).contains { $0.kinds.contains(.disk) && !$0.kinds.contains(.camera) }
    }

    /// What a device can be on USB, by the numbers of the standard.
    private enum Kind: Int { case camera = 6, disk = 8 }

    private static func devices(from brand: CameraBrand) -> [(link: USBLink, kinds: Set<Kind>)] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator)
                == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var found: [(link: USBLink, kinds: Set<Kind>)] = []
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(device, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard value("idVendor") as? Int == brand.vendorID, let speed = value("Device Speed") as? Int else { continue }
            let name = switch speed {
            case ...1: "USB 1"
            case 2: "USB 2 (480 Mbit/s)"
            case 3: "USB 3 (5 Gbit/s)"
            default: "USB 3 (10 Gbit/s or more)"
            }
            found.append((USBLink(product: value("USB Product Name") as? String, name: name, isFast: speed >= 3,
                                  isBehindHub: isBehindHub(location: value("locationID") as? Int ?? 0)), kinds(of: device)))
        }
        return found
    }

    private static func kinds(of device: io_object_t) -> Set<Kind> {
        var parts: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(device, kIOServicePlane, &parts) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(parts) }
        var kinds: Set<Kind> = []
        while case let part = IOIteratorNext(parts), part != 0 {
            defer { IOObjectRelease(part) }
            let number = IORegistryEntryCreateCFProperty(part, "bInterfaceClass" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
            if let kind = number.flatMap(Kind.init) { kinds.insert(kind) }
        }
        return kinds
    }

    /// After the two digits of the bus, the location has one digit for each port on the way.
    static func isBehindHub(location: Int) -> Bool { location & 0x0F_FFFF != 0 }
}

/// Resumes a continuation exactly once, whichever of reply and timeout comes first.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<PTPReply, Error>?

    init(_ continuation: CheckedContinuation<PTPReply, Error>) {
        self.continuation = continuation
    }

    func finish(_ result: Result<PTPReply, Error>) {
        let waiting = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
    }
}

/// Lets one caller through at a time, in the order they arrived.
private actor TurnGate {
    private var isBusy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        if !isBusy {
            isBusy = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func leave() {
        if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() }
    }
}

/// Tells connected cameras apart, also two of the same model.
typealias CameraID = String

/// Finds the cameras on USB that the app can speak to, and opens them.
final class CameraFinder: NSObject, ICDeviceBrowserDelegate, ICCameraDeviceDelegate {
    var onStatus: ((CameraID, String) -> Void)?
    /// The identity of a camera is also its name on screen.
    var onConnect: ((CameraID, CameraDriver) -> Void)?
    var onDisconnect: ((CameraID) -> Void)?
    var onOpenFailed: ((CameraID, any Error) -> Void)?

    private final class Link {
        let id: CameraID
        let camera: ICCameraDevice
        var transport: USBTransport?
        var opening = 0
        /// Whether macOS opens this camera in its usual way, which reads the list of all files on the card first.
        var isPlain = CameraFinder.isQuickWayBad
        /// When it was asked for, when it was open, and when macOS had read the card, for the timing report.
        var asked = ContinuousClock.now
        var opened: ContinuousClock.Instant?
        var read: ContinuousClock.Instant?

        init(id: CameraID, camera: ICCameraDevice) { (self.id, self.camera) = (id, camera) }
    }

    private let browser = ICDeviceBrowser()
    private var links: [Link] = []
    /// Once it failed, no camera has to wait for it again until the next start.
    private static var isQuickWayBad = false

    /// Whether macOS has announced a camera. It stays silent until someone allows the app to use removable volumes.
    var hasFound: Bool { !links.isEmpty }

    func start() {
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(
            rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)!
        browser.start()
    }

    /// Starts over with a camera that is plugged in, as unplugging it would.
    /// - Returns: false when it is not there.
    func reopen(_ id: CameraID?, after delay: TimeInterval) -> Bool {
        guard let link = links.first(where: { $0.id == id }) else { return false }
        link.transport?.close()
        link.transport = nil
        // Something went wrong, so nothing out of the ordinary is tried again. Soon after opening, it can be the cause.
        if !link.isPlain, link.asked.duration(to: .now) < .seconds(30) { Self.isQuickWayBad = true }
        link.isPlain = true
        link.camera.requestCloseSession()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.links.contains(where: { $0 === link }), link.transport == nil else { return }
            self.open(link)
        }
        return true
    }

    /// Looks for cameras from the start, also one that was given up.
    func lookAgain() {
        let waiting = links.filter { $0.transport == nil }
        if !waiting.isEmpty { return waiting.forEach { _ = reopen($0.id, after: 1) } }
        // With another camera at work, the search must not be interrupted.
        guard links.isEmpty else { return }
        browser.stop()
        browser.start()
    }

    /// Asks macOS to let the first command through before it has read the whole card, which takes seconds when the card
    /// holds many photos. This choice is not in Apple's documentation, so it is looked up when the app runs: without it,
    /// or if it fails, the camera is opened in the usual way.
    private static let tetheringFirst: [ICSessionOptions: Any]? = {
#if APPSTORE
        // Apple turns away apps that use what it has not documented.
        return nil
#else
        guard let library = dlopen("/System/Library/Frameworks/ImageCaptureCore.framework/ImageCaptureCore", RTLD_LAZY),
              let place = dlsym(library, "ICEnumerationPrioritizeTethering"),
              let name = place.assumingMemoryBound(to: NSString?.self).pointee else { return nil }
        return [ICSessionOptions(rawValue: name as String): true]
#endif
    }()

    private func open(_ link: Link) {
        link.opening += 1
        (link.asked, link.opened, link.read) = (.now, nil, nil)
        let attempt = link.opening
        func isWaiting() -> Bool { link.opening == attempt && links.contains { $0 === link } && link.transport == nil }
        guard !link.isPlain, let options = Self.tetheringFirst else {
            link.isPlain = true
            link.camera.requestOpenSession()
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                guard let self, isWaiting() else { return }
                self.onOpenFailed?(link.id, CameraError.noReply)
            }
            return
        }
        let openPlainly: () -> Void = { [weak self] in
            guard let self, isWaiting() else { return }
            _ = self.reopen(link.id, after: 0.5)
        }
        link.camera.requestOpenSession(options: options) { [weak self] error in
            self?.onMain {
                guard isWaiting() else { return }
                if error == nil { self?.didOpen(link) } else { openPlainly() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: openPlainly)
    }

    /// Gives up a connection. `lookAgain` or the cable starts a new one.
    func release(_ id: CameraID?) {
        for link in links where link.id == id { end(link) }
    }

    func closeAll() {
        links.forEach(end)
        links = []
    }

    private func end(_ link: Link) {
        link.transport?.close()
        link.transport = nil
        link.camera.requestCloseSession()
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        onMain { [self] in
            guard let found = device as? ICCameraDevice, !links.contains(where: { $0.camera === found }),
                  let brand = CameraBrand.all.first(where: { $0.vendorID == Int(found.usbVendorID) }) else { return }
            // One that drops off and comes back can be announced again without having been taken away. Two cameras are never in
            // the same place, so the one that was there is gone.
            if found.usbLocationID != 0, let old = links.first(where: { $0.camera.usbLocationID == found.usbLocationID }) { didRemove(old.camera) }
            let name = found.name ?? loc("\(brand.name) camera")
            // Two bodies of one model give the same name.
            var id = name, number = 2
            while links.contains(where: { $0.id == id }) {
                id = "\(name) (\(number))"
                number += 1
            }
            let link = Link(id: id, camera: found)
            links.append(link)
            found.delegate = self
            onStatus?(id, "Opening \(id)…")
            open(link)
        }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        didRemove(device)
    }

    func didRemove(_ device: ICDevice) {
        onMain { [self] in
            guard let index = links.firstIndex(where: { $0.camera === device }) else { return }
            let link = links.remove(at: index)
            link.transport?.close()
            onDisconnect?(link.id)
        }
    }

    func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {
        onMain { [self] in
            guard let link = links.first(where: { $0.camera === device }), link.transport == nil else { return }
            guard let error else { return didOpen(link) }
            // While the quick way is tried, `open` hears of it and goes on in the usual way.
            guard link.isPlain else { return }
            link.opening += 1
            onOpenFailed?(link.id, error)
        }
    }

    private func didOpen(_ link: Link) {
        guard let brand = CameraBrand.all.first(where: { $0.vendorID == Int(link.camera.usbVendorID) }) else { return }
        link.opening += 1
        link.opened = .now
        let transport = USBTransport(device: link.camera)
        link.transport = transport
        onConnect?(link.id, CameraDriver(brand: brand, transport: transport))
    }

    // Required by the protocol. The app follows the camera through its own events.
    func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem,
                      error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?,
                      for item: ICCameraItem, error: (any Error)?) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        onMain { [self] in links.first { $0.camera === device }?.read = .now }
    }

    /// How each camera was opened, for the timing report.
    var notes: [String] {
        links.map { link in
            func after(_ time: ContinuousClock.Instant?) -> String { time.map { loc("after \(Int(link.asked.duration(to: $0) / .milliseconds(1))) ms") } ?? "not yet" }
            return "Opening \(link.id): \(link.isPlain ? "the usual way" : "commands first"), open \(after(link.opened)), card read by macOS \(after(link.read))"
        }
    }

    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}
