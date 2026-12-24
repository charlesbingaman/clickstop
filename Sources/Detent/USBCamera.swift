import Cameras
import CanonPTP
import CameraSimulator
import Foundation
import IOKit
@preconcurrency import ImageCaptureCore

/// Which maker's language a camera speaks, found by the maker's USB number.
struct CameraBrand {
    let name: String
    let vendorID: Int
    /// The models that were tried with this app, by the names they give themselves. The README has the same list.
    let tried: Set<String>
    /// - Parameter previous: the lost connection to the same camera, if there was one.
    let connect: (any PTPTransport, _ previous: (any RemoteCamera)?) -> any RemoteCamera

    static let canon = CameraBrand(name: "Canon", vendorID: 0x04A9, tried: ["Canon EOS R5"]) { CameraSession(transport: $0, following: $1 as? CameraSession) }
    static let all = [canon]
}

/// A camera that is ready to be connected.
struct CameraDriver {
    let brand: CameraBrand
    let transport: any PTPTransport
    var isDemo = false

    func connect(_ previous: (any RemoteCamera)?) -> any RemoteCamera { brand.connect(transport, previous) }

    static func demo(_ camera: SimulatedCamera) -> CameraDriver { CameraDriver(brand: .canon, transport: camera, isDemo: true) }
}

/// Sends PTP commands through macOS's own camera support, so no driver or
/// Canon software is needed.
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
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator)
                == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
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
            return USBLink(product: value("USB Product Name") as? String, name: name, isFast: speed >= 3,
                           isBehindHub: isBehindHub(location: value("locationID") as? Int ?? 0))
        }
        return nil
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

/// Finds a camera on USB that the app can speak to, and opens it.
final class CameraFinder: NSObject, ICDeviceBrowserDelegate, ICCameraDeviceDelegate {
    var onStatus: ((String) -> Void)?
    var onConnect: ((String, CameraDriver) -> Void)?
    var onDisconnect: (() -> Void)?
    var onOpenFailed: ((any Error) -> Void)?

    private let browser = ICDeviceBrowser()
    private var camera: ICCameraDevice?
    private var transport: USBTransport?
    private var opening = 0

    func start() {
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(
            rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)!
        browser.start()
    }

    /// Starts over with the camera that is plugged in, as unplugging it would.
    /// - Returns: false when no camera is there.
    func reopen(after delay: TimeInterval) -> Bool {
        guard let camera else { return false }
        transport?.close()
        transport = nil
        camera.requestCloseSession()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.camera === camera, self.transport == nil else { return }
            self.open(camera)
        }
        return true
    }

    /// Looks for a camera from the start, also one that was given up.
    func lookAgain() {
        if reopen(after: 1) { return }
        browser.stop()
        browser.start()
    }

    private func open(_ camera: ICCameraDevice) {
        opening += 1
        let attempt = opening
        camera.requestOpenSession()
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.opening == attempt, self.camera === camera, self.transport == nil else { return }
            self.onOpenFailed?(CameraError.noReply)
        }
    }

    func closeCamera() {
        transport?.close()
        transport = nil
        camera?.requestCloseSession()
        camera = nil
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        onMain { [self] in
            guard camera == nil, let found = device as? ICCameraDevice,
                  CameraBrand.all.contains(where: { $0.vendorID == Int(found.usbVendorID) }) else { return }
            camera = found
            found.delegate = self
            onStatus?("Opening \(found.name ?? "camera")…")
            open(found)
        }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        didRemove(device)
    }

    func didRemove(_ device: ICDevice) {
        onMain { [self] in
            guard device === camera else { return }
            transport?.close()
            transport = nil
            camera = nil
            onDisconnect?()
        }
    }

    func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {
        onMain { [self] in
            guard let camera, device === camera, transport == nil,
                  let brand = CameraBrand.all.first(where: { $0.vendorID == Int(camera.usbVendorID) }) else { return }
            opening += 1
            if let error {
                onOpenFailed?(error)
                return
            }
            let transport = USBTransport(device: camera)
            self.transport = transport
            onConnect?(camera.name ?? "\(brand.name) camera", CameraDriver(brand: brand, transport: transport))
        }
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
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}
