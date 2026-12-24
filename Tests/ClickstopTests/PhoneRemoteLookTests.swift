import AppKit
import CameraSimulator
import ClientPage
import SwiftUI
import Testing
import WebKit
@testable import Clickstop

/// Opens the remote in WebKit as a phone and a tablet would, and draws it and the Mac's window, to look at.
/// Only with `PICTURES=<folder> swift test --filter PhoneRemoteLook`. Nothing appears on the screen.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PICTURES"] != nil)) struct PhoneRemoteLookTests {
    private let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PICTURES"] ?? "/tmp", isDirectory: true)

    private func until(_ what: String, _ isDone: () async throws -> Bool) async throws {
        for _ in 0..<750 { if try await isDone() { return } else { try await Task.sleep(for: .milliseconds(20)) } }
        Issue.record("Never happened: \(what)")
        throw CancellationError()
    }

    private func draw(_ view: some View, _ name: String) async throws {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for isDark in [false, true] {
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            window.contentView = host
            try await Task.sleep(for: .milliseconds(300))
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            let whole = try #require(window.contentView?.superview), picture = try #require(whole.bitmapImageRepForCachingDisplay(in: whole.bounds))
            whole.cacheDisplay(in: whole.bounds, to: picture)
            try #require(picture.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("\(name)-\(isDark ? "dark" : "light").png"))
        }
    }

    /// A browser with a memory of its own, never on the screen.
    private func browser(_ size: CGSize, agent: String) -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.websiteDataStore = .nonPersistent()
        settings.preferences.inactiveSchedulingPolicy = .none
        // The page rests while nobody can see it, and WebKit draws no movement then.
        settings.userContentController.addUserScript(WKUserScript(source: "Object.defineProperty(document, 'hidden', { get: () => false }); requestAnimationFrame = next => setTimeout(() => next(performance.now()), 16)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: settings)
        view.customUserAgent = agent
        return view
    }

    private func isTrue(_ view: WKWebView, _ script: String) async throws -> Bool { (try? await view.evaluateJavaScript(script)) as? Bool == true }

    private func picture(_ view: WKWebView, _ name: String) async throws {
        let image = try await view.takeSnapshot(configuration: nil)
        let data = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try data.write(to: folder.appendingPathComponent("\(name).png"))
    }

    @Test func aPhoneAndATabletInTheirBrowsers() async throws {
        let model = ShootingModel(), page = model.phone.page, window = PhoneRemoteView(remote: model.phone)
        (model.client.model, model.phone.model) = (model, model)
        let camera = SimulatedCamera(photo: DemoPicture.jpeg(width: 1600, phase: 0), frame: DemoPicture.jpeg(width: 960, phase: 0))
        model.startDemo(with: camera)
        try await until("connected") { model.isConnected && model.hasFrame }
        let moving = Task {
            let frames = (0..<30).map { DemoPicture.jpeg(width: 960, phase: Double($0) / 30) }
            for index in 0... where !Task.isCancelled { await camera.setFrame(frames[index % 30]); try? await Task.sleep(for: .milliseconds(15)) }
        }
        defer { moving.cancel() }
        try await draw(window, "window-off")
        page.isLocal = true
        model.phone.share()
        try await until("a code") { page.link != nil }
        try await draw(window, "window-code")

        let phone = browser(CGSize(width: 390, height: 763), agent: "Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 Version/27.0 Mobile/15E148 Safari/604.1")
        let isIn = "document.getElementById('entry').hidden && document.getElementById('live').naturalWidth > 0", asks = "!!document.getElementById('digits') && !document.getElementById('entry').hidden"
        let used = try #require(page.link), began = ContinuousClock.now
        phone.load(URLRequest(url: used))
        try await until("the scanned code lets in") { try await isTrue(phone, isIn) }
        print("From the scan to the live view: \(ContinuousClock.now - began)")
        try await until("the Mac knows") { page.guests.isIn.map(\.name) == ["iPhone"] && page.guests.invitation == nil }
        try await draw(window, "window-one-in")
        _ = try await phone.evaluateJavaScript("window.n = 0; new MutationObserver(() => window.n++).observe(document.getElementById('live'), { attributes: true, attributeFilter: ['src'] }); 0")
        let first = model.phone.frame()?.number ?? 0
        try await Task.sleep(for: .seconds(4))
        print("Live pictures a second: \(((try await phone.evaluateJavaScript("window.n")) as? Double ?? 0) / 4) in WebKit, \(Double((model.phone.frame()?.number ?? 0) - first) / 4) on the Mac")
        let opening = try await phone.evaluateJavaScript("""
            (() => { const key = nacl.randomBytes(32), big = Noise.seal(key, 1, new Uint8Array(300000)), open = n => { const from = performance.now(); for (let i = 0; i < n; i++) Noise.open(key, 1, big); return (performance.now() - from) / n; }; open(20); return open(40); })()
            """)
        print("Opening a live picture of 300 KB in WebKit: \(opening ?? "") ms")
        let before = await camera.exposures.count
        _ = try await phone.evaluateJavaScript("document.getElementById('shutter').click()")
        try await until("a photo") { await camera.exposures.count == before + 1 }
        try await until("its picture") { try await isTrue(phone, "(document.querySelector('#last img') || {}).naturalWidth > 0") }
        try await picture(phone, "phone")

        // The same code again, from another device.
        let tablet = browser(CGSize(width: 1180, height: 746), agent: "Mozilla/5.0 (Linux; Android 16; SM-X710) AppleWebKit/537.36 Chrome/143.0.0.0 Safari/537.36")
        tablet.load(URLRequest(url: used))
        try await until("a used code is refused") { try await isTrue(tablet, asks) }
        try await picture(tablet, "tablet-code")
        page.invite()
        try await until("another code") { page.guests.invitation?.digits != nil }
        try await draw(window, "window-next")
        let digits = try #require(page.guests.invitation?.digits)
        _ = try await tablet.evaluateJavaScript("document.getElementById('digits').value = '\(digits)'; document.getElementById('digits').dispatchEvent(new Event('input')); if (!document.getElementById('entry').hidden) document.getElementById('enter').click(); 0")
        try await until("the number lets in") { try await isTrue(tablet, isIn) }
        try await until("the strip") { try await isTrue(tablet, "(document.querySelector('#strip img') || {}).naturalWidth > 0") }
        try await picture(tablet, "tablet")
        try await until("two are in") { page.guests.isIn.count == 2 }
        try await draw(window, "window-two-in")

        page.remove(try #require(page.guests.isIn.first))
        try await until("the phone is out") { try await isTrue(phone, asks) }
        #expect(try await isTrue(tablet, isIn))
        #expect(page.guests.isIn.count == 1)
        page.stop()
        await model.shutDown()
    }
}
