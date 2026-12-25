// Tries the app's own Sony connection on a real camera, without the app. Every setting that it changes is put back.
// It takes a few photos, which go to the folder given, and never lists, writes or erases a card.
//   scripts/try-sony/build.sh && .build/try-sony <folder> [look] [settings] [photos] [burst] [bulb] [movie]
// "reach" tries what the camera does not list: zooming a power zoom lens and changing the shooting mode. "pace" measures its dials.
// "newer" is for bodies from 2020 on: zoom, shooting modes, focus points and lens steps in the way of the app, with pictures to compare.
// Three more only find out what a camera answers to: "wait" waits three seconds after connecting, "picture" asks for the
// live view's picture and "about" for its description, each just once and as the first question.
import Foundation
import ImageCaptureCore

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments
guard arguments.count > 1 else { print("try-sony <folder> [look] [settings] [photos] [burst] [bulb] [movie] [reach] [pace] [newer] [wait] [picture] [about]"); exit(2) }
let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
let steps = arguments.count > 2 ? Set(arguments.dropFirst(2)) : ["look", "settings", "photos"]
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

final class Notes: @unchecked Sendable {
    let start = Date(), lock = NSLock(), handle: FileHandle
    init(_ name: String) {
        let file = folder.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        handle = try! FileHandle(forWritingTo: file)
        _ = try? handle.seekToEnd()
    }
    func add(_ text: String, prints: Bool = false) {
        let line = String(format: "%8.3f  ", Date().timeIntervalSince(start)) + text
        lock.withLock { handle.write(Data((line + "\n").utf8)) }
        if prints { print(line) }
    }
}
let traffic = Notes("traffic.txt"), report = Notes("report.txt")
func say(_ text: String) { report.add(text, prints: true); traffic.add("# " + text) }

/// The link of the app, which writes down what goes over it.
final class Link: PTPTransport, @unchecked Sendable {
    let device: ICCameraDevice, gate = Gate(), lock = NSLock()
    var transaction: UInt32 = 0, report = Data(), reports = 0
    /// Never to be sent, whatever the code above asks for: what erases a card or a file.
    static let forbidden: Set<UInt16> = [0x100B, 0x100F, 0x1010, 0x1015]
    static let forbiddenControls: Set<UInt32> = [0xD2CA, 0xD2E2, 0xD61C]

    init(_ device: ICCameraDevice) { self.device = device }

    func send(_ operation: UInt16, _ parameters: [UInt32], payload: Data?) async throws -> PTPReply {
        guard !Self.forbidden.contains(operation), !parameters.contains(where: Self.forbiddenControls.contains) else { fatalError("Not allowed") }
        await gate.enter()
        let began = Date()
        let words = "\(String(operation, radix: 16)) \(parameters.map { String($0, radix: 16) }.joined(separator: " "))"
            + (payload.map { " <- " + $0.map { String(format: "%02x", $0) }.joined() } ?? "")
        do {
            let reply = try await exchange(operation, parameters, payload)
            await gate.leave()
            traffic.add("\(words) -> \(String(reply.code, radix: 16)), \(reply.data.count) bytes, \(Int(Date().timeIntervalSince(began) * 1000)) ms")
            if operation == 0x9209, reply.data != report {
                report = reply.data
                reports += 1
                traffic.add("report \(reports) is another one")
                try? reply.data.write(to: folder.appendingPathComponent(String(format: "report-%03d.bin", reports)))
            }
            return reply
        } catch {
            await gate.leave()
            traffic.add("\(words) -> \(error)")
            throw error
        }
    }

    private func exchange(_ operation: UInt16, _ parameters: [UInt32], _ payload: Data?) async throws -> PTPReply {
        let command: Data = lock.withLock {
            transaction &+= 1
            return PTPContainer.command(operation, transaction: transaction, parameters)
        }
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once(continuation)
            DispatchQueue.global().asyncAfter(deadline: .now() + 15) { once.finish(.failure(CameraError.noReply)) }
            DispatchQueue.main.async { [device] in
                device.requestSendPTPCommand(command, outData: payload) { first, second, error in
                    if let error { return once.finish(.failure(CameraError.linkFailed(error.localizedDescription))) }
                    if let response = PTPContainer.response(second) {
                        once.finish(.success(PTPReply(code: response.code, parameters: response.parameters, data: first)))
                    } else if let response = PTPContainer.response(first) {
                        once.finish(.success(PTPReply(code: response.code, parameters: response.parameters, data: second)))
                    } else {
                        traffic.add("unreadable: \(first.prefix(64).map { String(format: "%02x", $0) }.joined()) and \(second.prefix(64).map { String(format: "%02x", $0) }.joined())")
                        once.finish(.failure(CameraError.malformedReply))
                    }
                }
            }
        }
    }
}

final class Once: @unchecked Sendable {
    let lock = NSLock()
    var continuation: CheckedContinuation<PTPReply, Error>?
    init(_ continuation: CheckedContinuation<PTPReply, Error>) { self.continuation = continuation }
    func finish(_ result: Result<PTPReply, Error>) {
        let waiting = lock.withLock { () -> CheckedContinuation<PTPReply, Error>? in
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
    }
}

actor Gate {
    var isBusy = false, waiting: [CheckedContinuation<Void, Never>] = []
    func enter() async {
        if !isBusy { isBusy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    func leave() { if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() } }
}

final class Finder: NSObject, ICDeviceBrowserDelegate, ICCameraDeviceDelegate {
    let browser = ICDeviceBrowser()
    var camera: ICCameraDevice?, isOpen = false, fault: (any Error)?
    func begin() {
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)!
        browser.start()
    }
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let found = device as? ICCameraDevice, found.usbVendorID == 0x054C, camera == nil else { return }
        camera = found
        found.delegate = self
        say("macOS sees \(found.name ?? "a camera"), product \(String(found.usbProductID, radix: 16))")
    }
    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) { didRemove(device) }
    func didRemove(_ device: ICDevice) { if device === camera { say("The camera is gone"); camera = nil } }
    func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) { (isOpen, fault) = (error == nil, error) }
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) { say("macOS has read the contents") }
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) { traffic.add("event " + eventData.map { String(format: "%02x", $0) }.joined()) }
    func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: (any Error)?) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}

func ms(_ from: Date) -> Int { Int(Date().timeIntervalSince(from) * 1000) }

final class Store: @unchecked Sendable { var data = Data(); func add(_ part: Data) { data.append(part) } }

/// Takes in what arrives, as the app does.
func collect(_ count: Int, from session: SonySession, seconds: Double, since: Date) async throws -> Int {
    var found = 0
    let end = Date().addingTimeInterval(seconds)
    while Date() < end, found < count {
        try await session.pollEvents()
        for photo in await session.takePendingObjects() {
            found += 1
            let store = Store()
            do { try await session.download(photo) { store.add($0) } } catch { say("  \(photo.fileName): \(error)") }
            try store.data.write(to: folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(photo.fileName)"))
            await session.confirmStored(photo)
            say("  \(photo.fileName), format \(String(photo.format, radix: 16)), said \(photo.size), got \(store.data.count) bytes, \(ms(since)) ms after the shutter, only here: \(photo.isHeldForHost)")
        }
        try await Task.sleep(nanoseconds: 20_000_000)
    }
    return found
}

func change(_ setting: CameraSetting, to name: String, on session: SonySession) async {
    let from = await session.status.values[setting]?.name ?? "nothing", began = Date()
    do {
        try await session.setAndWait(setting, to: SettingValue(name))
        say("  \(setting) \(from) -> \(await session.status.values[setting]?.name ?? "nothing") in \(ms(began)) ms")
    } catch { say("  \(setting) \(from) -> \(name) FAILED after \(ms(began)) ms: \(error.localizedDescription) Now \(await session.status.values[setting]?.name ?? "nothing")") }
}

func describe(_ session: SonySession) async {
    let status = await session.status
    say("Battery \(status.battery.map(String.init) ?? "?"), left \(status.photosLeft.map(String.init) ?? "?"), on card too: \(status.keepsPhotosOnCard), can \(status.abilities.map { "\($0)" }.sorted())")
    for (setting, value) in status.values.sorted(by: { "\($0.key)" < "\($1.key)" }) {
        say("  \(setting) = \(value.name) of \((status.choices[setting] ?? []).map(\.name))")
    }
}

/// Another value to try: the next but one, or the one before.
func other(_ setting: CameraSetting, _ step: Int, on session: SonySession) async -> String? {
    let status = await session.status
    guard let now = status.values[setting], let all = status.choices[setting], all.count > 1, let index = all.firstIndex(of: now) else { return nil }
    let next = min(max(index + step, 0), all.count - 1)
    return next == index ? all[max(index - abs(step), 0)].name : all[next].name
}

func run() async throws {
    let finder = Finder()
    await MainActor.run { finder.begin() }
    for _ in 0..<150 where finder.camera == nil { try await Task.sleep(nanoseconds: 200_000_000) }
    guard finder.camera != nil else { return say("No Sony camera") }
    try await Task.sleep(nanoseconds: 800_000_000)
    guard let camera = finder.camera else { return say("It went away") }
    await MainActor.run { camera.requestOpenSession() }
    for _ in 0..<100 where !finder.isOpen && finder.fault == nil { try await Task.sleep(nanoseconds: 100_000_000) }
    guard finder.isOpen else { return say("Not opened: \(finder.fault?.localizedDescription ?? "no answer")") }
    let link = Link(camera), session = SonySession(transport: link)
    var began = Date()
    try await session.open()
    say("Connected in \(ms(began)) ms")
    await describe(session)
    let before = await session.status.values

    if steps.contains("wait") {
        for _ in 0..<15 { try await Task.sleep(nanoseconds: 200_000_000); try await session.pollEvents() }
        say("Waited three seconds")
    }
    for (step, operation) in [("picture", PTPOperation.getObject), ("about", PTPOperation.getObjectInfo)] where steps.contains(step) {
        for (name, operation, parameters) in [(step, operation, [SonyObject.liveView]), ("settings after it", SonyOperation.getProperties, [])] {
            do {
                let reply = try await link.send(operation, parameters, payload: nil)
                say("\(name): \(String(reply.code, radix: 16)), \(reply.data.count) bytes, \(reply.data.prefix(48).map { String(format: "%02x", $0) }.joined(separator: " "))")
                if operation == PTPOperation.getObject { try reply.data.write(to: folder.appendingPathComponent("live.bin")) }
            } catch { say("\(name): \(error)") }
        }
    }
    if steps.contains("look") {
        try await session.startLiveView()
        var frames = 0, sizes = 0
        began = Date()
        while Date().timeIntervalSince(began) < 5 {
            if let frame = try await session.liveFrame() {
                if frames == 0 { say("First picture after \(ms(began)) ms"); try frame.jpeg.write(to: folder.appendingPathComponent("live.jpg")) }
                frames += 1
                sizes += frame.jpeg.count
            } else { try await Task.sleep(nanoseconds: frames == 0 ? 100_000_000 : 5_000_000) }
            try await session.pollEvents()
        }
        say("Live view: \(frames) pictures in 5 s, \(sizes / max(frames, 1)) bytes each")
    }
    if steps.contains("reach") {
        func raw(_ code: UInt16) async -> Int64 { await session.entries[code]?.value ?? -1 }
        func picture(_ name: String) async throws {
            for _ in 0..<60 {
                if let frame = try await session.liveFrame() { return try frame.jpeg.write(to: folder.appendingPathComponent(name + ".jpg")) }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            say("  no picture for \(name)")
        }
        func answer(_ name: String, _ operation: UInt16, _ code: UInt16, _ payload: [UInt8]) async {
            do { say("  \(name): \(String(try await link.send(operation, [UInt32(code)], payload: Data(payload)).code, radix: 16))") } catch { say("  \(name): \(error)") }
        }
        func pause(_ milliseconds: UInt64) async throws { try await Task.sleep(nanoseconds: milliseconds * 1_000_000); try await session.read() }
        // 0xD2D1 moves the lens of newer bodies and is not listed here either: whether anything at all gets an OK.
        say("Zoom")
        await answer("a control that it cannot have", SonyOperation.control, 0xD2D1, [0, 0])
        for (number, (name, operation, start, stop)) in [
            ("closer, one byte", SonyOperation.control, [UInt8(1)], [UInt8(0)]), ("wider, one byte", SonyOperation.control, [0xFF], [0]),
            ("closer, two bytes", SonyOperation.control, [1, 0], [0, 0]), ("wider, two bytes", SonyOperation.control, [0xFF, 0xFF], [0, 0]),
            ("closer, as a setting", SonyOperation.setProperty, [1], [0]), ("wider, as a setting", SonyOperation.setProperty, [0xFF], [0]),
        ].enumerated() {
            if number == 0 { try await picture("zoom-0") }
            await answer(name, operation, 0xD2DD, start)
            try await pause(1500)
            await answer("stop", operation, 0xD2DD, stop)
            try await pause(300)
            try await picture("zoom-\(number + 1)")
        }
        let mode = await raw(0x500E)
        say("Shooting mode, now \(String(mode, radix: 16))")
        for next in [Int64(2), mode] {
            await answer("to \(String(next, radix: 16)) as a control", SonyOperation.control, 0x500E, [UInt8(next & 0xFF), UInt8(next >> 8 & 0xFF)])
            try await pause(1200)
            say("  it says \(String(await raw(0x500E), radix: 16))")
        }
    }
    if steps.contains("newer") {
        func picture(_ name: String) async throws {
            for _ in 0..<100 {
                if let frame = try await session.liveFrame() { return try frame.jpeg.write(to: folder.appendingPathComponent(name + ".jpg")) }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            say("  no picture for \(name)")
        }
        func pause(_ milliseconds: UInt64) async throws { try await Task.sleep(nanoseconds: milliseconds * 1_000_000); try await session.read() }
        say("Zoom")
        try await picture("zoom-0")
        for (number, movement) in [LensZoom.closer, .wider].enumerated() {
            do {
                try await session.zoomLens(movement)
                try await pause(1000)
                try await session.zoomLens(.stop)
                try await pause(400)
                try await picture("zoom-\(number + 1)")
                say("  \(movement), focal length \(await session.entries[0xD214]?.value ?? -1)")
            } catch { say("  \(movement) FAILED: \(error.localizedDescription)") }
        }
        say("Shooting modes")
        let mode = await session.status.values[.mode]?.name
        for next in await session.status.choices[.mode] ?? [] { await change(.mode, to: next.name, on: session) }
        if let mode { await change(.mode, to: mode, on: session) }
        say("Focus points")
        let area = await session.status.values[.focusArea]?.name
        for (name, place) in [("left and high", CGPoint(x: 0.25, y: 0.25)), ("right and low", CGPoint(x: 0.75, y: 0.75)), ("middle", CGPoint(x: 0.5, y: 0.5))] {
            began = Date()
            do { say("  \(name): \(try await session.focus(at: place)) after \(ms(began)) ms, focus area \(await session.status.values[.focusArea]?.name ?? "not given")") } catch { say("  \(name) FAILED: \(error.localizedDescription)") }
        }
        if let area { await change(.focusArea, to: area, on: session) }
        say("Lens steps")
        for direction in [FocusDirection.near, .far] {
            do { try await session.moveFocus(.large, direction); try await pause(600); say("  \(direction): sent") } catch { say("  \(direction) FAILED: \(error.localizedDescription)") }
        }
    }
    if steps.contains("pace") {
        // How fast single steps can follow each other, and what becomes of several at once.
        for (setting, property) in [(CameraSetting.shutterSpeed, SonyProperty.shutterSpeed), (.aperture, .aperture), (.iso, .iso)] {
            guard let start = await session.status.values[setting]?.name else { continue }
            say("\(setting) from \(start)")
            for (name, sends, gap) in [("5 at once", [UInt8(5)], UInt64(0)), ("5 without a pause", [1, 1, 1, 1, 1], 0), ("5, each after 50 ms", [1, 1, 1, 1, 1], 50),
                                       ("5, each after 120 ms", [1, 1, 1, 1, 1], 120), ("5, each after 250 ms", [1, 1, 1, 1, 1], 250)] {
                began = Date()
                for steps in sends {
                    _ = try await link.send(SonyOperation.control, [UInt32(property.rawValue)], payload: Data([steps]))
                    if gap > 0 { try await Task.sleep(nanoseconds: gap * 1_000_000) }
                }
                var seen = [start], times: [String] = []
                let sent = ms(began)
                while ms(began) < sent + 2200 {
                    try await session.read()
                    if let now = await session.status.values[setting]?.name, now != seen.last { seen.append(now); times.append("\(now) at \(ms(began))") }
                    try await Task.sleep(nanoseconds: 15_000_000)
                }
                say("  \(name): sent in \(sent) ms, then \(times.joined(separator: ", "))")
                try await session.setAndWait(setting, to: SettingValue(start))
                for _ in 0..<40 { try await session.read(); try await Task.sleep(nanoseconds: 25_000_000) }
            }
        }
    }
    if steps.contains("settings") {
        say("Dials")
        for setting in [CameraSetting.shutterSpeed, .aperture, .iso, .exposureCompensation] {
            guard let start = await session.status.values[setting]?.name, let near = await other(setting, 1, on: session), let far = await other(setting, 7, on: session) else { say("  \(setting): nothing to choose"); continue }
            for name in [near, far, start] { await change(setting, to: name, on: session) }
        }
        say("Words")
        for setting in [CameraSetting.quality, .whiteBalance, .metering, .drive, .focusMode, .aspectRatio, .autoLighting] {
            guard let start = await session.status.values[setting]?.name, let next = await other(setting, 1, on: session) else { say("  \(setting): nothing to choose"); continue }
            for name in [next, start] { await change(setting, to: name, on: session) }
        }
    }
    if steps.contains("photos") {
        for (name, focuses) in [("with autofocus", true), ("without autofocus", false)] {
            say("A photo \(name)")
            began = Date()
            do {
                try await session.takePhoto(autofocus: focuses)
                say("  shutter done after \(ms(began)) ms")
                if try await collect(2, from: session, seconds: 6, since: began) == 0 { say("  NOTHING CAME") }
            } catch { say("  FAILED: \(error.localizedDescription)") }
        }
        let quality = await session.status.values[.quality]?.name
        if let pair = await session.status.choices[.quality]?.first(where: { $0.name.hasPrefix("RAW + ") })?.name, pair != quality {
            await change(.quality, to: pair, on: session)
            say("RAW and JPEG")
            began = Date()
            do {
                try await session.takePhoto(autofocus: false)
                _ = try await collect(2, from: session, seconds: 10, since: began)
            } catch { say("  FAILED: \(error.localizedDescription)") }
            if let quality { await change(.quality, to: quality, on: session) }
        }
    }
    if steps.contains("burst") {
        let drive = await session.status.values[.drive]?.name
        if let fast = await session.status.choices[.drive]?.first(where: { $0.name.hasPrefix("Continuous") })?.name {
            await change(.drive, to: fast, on: session)
            say("The shutter held for a second")
            began = Date()
            do {
                try await session.holdShutter(autofocus: false)
                try await Task.sleep(nanoseconds: 1_000_000_000)
                await session.letGo()
                say("  \(try await collect(40, from: session, seconds: 12, since: began)) photos")
            } catch { await session.letGo(); say("  FAILED: \(error.localizedDescription)") }
            if let drive { await change(.drive, to: drive, on: session) }
        }
    }
    if steps.contains("bulb") {
        say("Bulb for two seconds")
        do {
            try await session.setAndWait(.mode, to: SettingValue("Bulb"))
            began = Date()
            try await session.startBulb()
            try await Task.sleep(nanoseconds: 2_000_000_000)
            try await session.endBulb()
            _ = try await collect(1, from: session, seconds: 10, since: began)
        } catch { say("  FAILED: \(error.localizedDescription)") }
        try? await session.setAndWait(.mode, to: SettingValue("M"))
    }
    if steps.contains("movie") {
        say("A movie of two seconds, onto the card")
        do {
            try await session.startMovie()
            say("  recording: \(await session.status.isRecording)")
            try await Task.sleep(nanoseconds: 2_000_000_000)
            try await session.stopMovie()
            say("  recording: \(await session.status.isRecording)")
        } catch { say("  FAILED: \(error.localizedDescription)") }
    }
    // One that was waiting in the camera is nowhere else.
    _ = try await collect(1, from: session, seconds: 0.2, since: Date())
    // Everything as it was.
    let after = await session.status.values
    for (setting, value) in before where after[setting] != value && value.amount == nil || steps.contains("settings") && after[setting] != value {
        say("Not as before: \(setting) was \(value.name), is \(after[setting]?.name ?? "nothing")")
        await change(setting, to: value.name, on: session)
    }
    for note in await session.notes { say(note) }
    await session.close()
    await MainActor.run { camera.requestCloseSession() }
    try await Task.sleep(nanoseconds: 800_000_000)
}

Task {
    var code: Int32 = 0
    do { try await run() } catch { say("Stopped: \(error) \(error.localizedDescription)"); code = 1 }
    say("Done")
    exit(code)
}
RunLoop.main.run()
