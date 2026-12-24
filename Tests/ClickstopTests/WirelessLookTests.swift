import AppKit
import CameraSimulator
import SwiftUI
import Testing
@testable import Clickstop

/// Draws the Wi-Fi window in each of its states, to look at. Only with `PICTURES=<folder> swift test --filter WirelessLook`.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["PICTURES"] != nil)) struct WirelessLookTests {
    init() { Storage.defaults.removeObject(forKey: "wirelessCameras") }

    private func until(_ isDone: () -> Bool) async throws {
        for _ in 0..<1500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone())
    }

    private func draw(_ view: some View, _ name: String) async throws {
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PICTURES"]!, isDirectory: true)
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

    @Test func eachState() async throws {
        let model = ShootingModel(), settings = ScreenSettings(), picture = DemoPicture.jpeg(width: 1600, phase: 0)
        // As large as a small photo, because the copying speed is only shown for real ones.
        let photo = picture + Data(count: 3_000_000)
        let camera = try SimulatedWirelessCamera(SimulatedCamera(photo: photo, frame: picture), answer: .ok(after: .seconds(6)))
        let view = WirelessView(wireless: model.wireless)
        camera.setAway(true)
        model.startDemo(with: camera)
        model.wireless.show(true)
        try await draw(view, "1-searching")
        try await draw(ConnectionHelp(model: model, help: settings.help).frame(width: 700), "2-main-window-before")
        camera.setAway(false)
        try await until { model.wireless.cameras.first?.stage == .ready }
        try await draw(view, "3-found")
        let id = try #require(model.wireless.cameras.first).id
        model.wireless.connect(id)
        try await until { model.wireless.cameras.first?.stage == .asking }
        try await draw(view, "4-asking")
        try await draw(ConnectionHelp(model: model, help: settings.help).frame(width: 700), "5-main-window-asking")
        try await until { model.isConnected }
        model.pressShutter(autofocus: false)
        try await until { model.timings.summary(.downloadRate) != nil }
        try await draw(view, "6-connected")
        try await draw(CameraDetails(model: model, lightroom: model.lightroom, copies: model.copies, space: model.space, importer: model.importer, sends: false), "7-camera-panel")
        camera.setAway(true)
        try await until { model.wireless.cameras.first?.stage == .away }
        try await draw(view, "8-away")
        await model.shutDown()

        Storage.defaults.removeObject(forKey: "wirelessCameras")
        let other = ShootingModel(), refusing = try SimulatedWirelessCamera(SimulatedCamera(photo: photo, frame: picture), answer: .cancel)
        other.startDemo(with: refusing)
        other.wireless.show(true)
        try await until { other.wireless.cameras.first?.stage == .ready }
        other.wireless.connect(id)
        try await until { if case .failed? = other.wireless.cameras.first?.stage { true } else { false } }
        try await draw(WirelessView(wireless: other.wireless), "9-refused")
        await other.shutDown()
    }
}
