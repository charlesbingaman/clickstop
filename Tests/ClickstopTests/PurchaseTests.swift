import AppKit
import CameraSimulator
import Foundation
import Shortcuts
import SwiftUI
import Testing
import Trial
@testable import Clickstop

/// The trial of the App Store version, with a pretend shop and the simulated camera in place of a real one.
@MainActor
@Suite(.serialized) struct PurchaseTests {
    init() { Storage.defaults.removeObject(forKey: "access") }

    private final class Clock { var now = Date() }

    private func until(_ isDone: () -> Bool, _ place: SourceLocation = #_sourceLocation) async throws {
        // Beside all the other tests, the simulated camera can take long.
        for _ in 0..<1500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone(), sourceLocation: place)
    }

    private func ready(_ stage: String, _ clock: Clock = Clock()) async throws -> (Purchases, PretendShop) {
        let shop = try #require(PretendShop(stage)), purchases = Purchases(shop: shop, holdsDemo: true, now: { clock.now })
        var isReady = false
        purchases.begin { isReady = true }
        try await until { isReady && (purchases.price != nil || purchases.isOffline) }
        return (purchases, shop)
    }

    private func camera() -> SimulatedCamera { SimulatedCamera(photo: Data(count: 1_112_251), frame: DemoPicture.jpeg(width: 480, phase: 0)) }

    @Test func withoutAShopNothingIsLimited() async throws {
        let model = ShootingModel()
        #expect(!model.purchases.isLimited && model.purchases.isOpen && model.purchases.timeLeft == nil && !model.purchases.isBasic && model.purchases.allows())
        var isCalled = false
        model.purchases.begin { isCalled = true }
        #expect(isCalled, "Without a shop, nothing waits")
    }

    @Test func theCameraWaitsForTheTrialAndThenConnects() async throws {
        let (purchases, _) = try await ready("new"), model = ShootingModel(purchases: purchases)
        model.start()
        model.startDemo(with: camera())
        #expect(model.heldCamera != nil && !model.isConnected && !model.isConnecting)
        purchases.get(.trial, in: nil)
        try await until { model.isConnected && model.hasFrame }
        #expect(model.heldCamera == nil && purchases.daysLeft == 14)
        await model.shutDown()
    }

    /// The free version: live view and shutter, and the photos stay on the card.
    @Test func afterTheTrialTheCameraStillWorks() async throws {
        let (purchases, _) = try await ready("over"), model = ShootingModel(purchases: purchases)
        var offers = 0
        purchases.offer = { offers += 1 }
        model.showsNewPhotos = true
        model.start()
        model.startDemo(with: SimulatedCamera(photo: DemoPicture.jpeg(width: 900, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        try await until { model.isConnected && model.hasFrame }
        #expect(purchases.isBasic && model.heldCamera == nil)
        model.takePhoto(autofocus: false)
        try await until { model.glance != nil }
        #expect(model.lastPhotoImage == nil && model.desk.items.isEmpty, "It is shown, and not saved")
        #expect(offers == 0, "Nobody is asked for money while shooting")
        #expect(!purchases.allows() && offers == 1)

        purchases.get(.trial, in: nil)
        try await until { purchases.note != nil }
        #expect(purchases.isBasic, "The trial can be used once")
        purchases.get(.unlock, in: nil)
        try await until { purchases.stage == .bought }
        #expect(model.isConnected && purchases.note == nil && purchases.allows())
        model.takePhoto(autofocus: false)
        try await until { model.lastPhotoImage != nil }
        await model.shutDown()
    }

    @Test func whatLiesOverTheLiveViewComesBackWithPremium() {
        let settings = ScreenSettings(), before = settings.choices
        defer { settings.choices = before }
        (settings.choices.showsHistogram, settings.choices.tools.peaking, settings.choices.isMirrored) = (true, true, true)
        settings.isBasic = true
        #expect(!settings.choices.showsHistogram && !settings.choices.tools.peaking && !settings.choices.isMirrored)
        #expect(settings.isLocked(.histogram, in: .live) && !settings.isLocked(.histogram, in: .photo))
        settings.isBasic = false
        #expect(settings.choices.showsHistogram && settings.choices.tools.peaking && settings.choices.isMirrored)
    }

    @Test func whatStaysFree() {
        for command in [KeyCommand.importPhotos, .series, .voice, .newShoot, .phoneRemote, .setup1, .combine] { #expect(command.needsPremium(isPhoto: true) && command.needsPremium(isPhoto: false)) }
        for command in [KeyCommand.zoom, .cameraSettings, .library, .export, .adjust] { #expect(!command.needsPremium(isPhoto: false)) }
    }

    /// The copy for practice has everything, also after the trial.
    @Test func practiceIsNeverBasic() throws {
        #expect(!Purchases(shop: try #require(PretendShop("over")), isPractice: true).isBasic)
    }

    @Test func aShootGoesOnWhenTheTrialEnds() async throws {
        let clock = Clock(), (purchases, _) = try await ready("ending", clock), model = ShootingModel(purchases: purchases)
        model.start()
        model.startDemo(with: SimulatedCamera(photo: DemoPicture.jpeg(width: 900, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        try await until { model.isConnected && model.hasFrame }
        clock.now += 86_400 * 0.6
        purchases.look()
        #expect(purchases.isOpen && purchases.daysLeft == nil)
        model.takePhoto(autofocus: false)
        // Not by the number of photos: the other tests save into the same folder.
        try await until { model.lastPhotoImage != nil }
        clock.now += 86_400
        purchases.look()
        #expect(purchases.isOpen && !purchases.isBasic && model.isConnected, "Nothing changes while a camera is connected")
        await model.shutDown()
        purchases.look()
        #expect(purchases.isBasic)
    }

    @Test func aCancelledOrWaitingPurchaseOpensNothing() async throws {
        let (purchases, shop) = try await ready("new")
        await shop.answers(.cancelled)
        purchases.get(.unlock, in: nil)
        try await until { !purchases.isBusy }
        #expect(!purchases.isOpen && purchases.note == nil)
        await shop.answers(.waiting)
        purchases.get(.unlock, in: nil)
        try await until { !purchases.isBusy }
        #expect(!purchases.isOpen && purchases.note?.contains("approval") == true)
        purchases.restore()
        try await until { !purchases.isBusy }
        #expect(purchases.note?.contains("no purchase") == true)
    }

    @Test func itIsRememberedWithoutTheAppStore() async throws {
        let (first, _) = try await ready("running")
        #expect(first.daysLeft == 9)
        // The next start, on location: the App Store says nothing.
        let next = Purchases(shop: PretendShop(.init(), price: nil), holdsDemo: true)
        var isCalled = false
        next.begin { isCalled = true }
        #expect(isCalled && next.daysLeft == 9, "At once, without waiting for an answer")
        try await until { next.isOffline }
        #expect(next.isOpen)
    }

    /// Photos that wait are counted and never hidden.
    @Test func theImportNeedsPremium() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trial \(UUID().uuidString)/DCIM/100EOSR5", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent().deletingLastPathComponent()) }
        for (name, days) in [("IMG_0001.JPG", 12.0), ("IMG_0002.JPG", 11), ("IMG_0003.JPG", 1), ("IMG_0004.JPG", 0)] {
            let file = folder.appendingPathComponent(name)
            try DemoPicture.jpeg(width: 320, phase: days).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -days * 86_400), .creationDate: Date(timeIntervalSinceNow: -days * 86_400)], ofItemAtPath: file.path)
        }
        let (purchases, _) = try await ready("over"), model = ShootingModel(purchases: purchases), importer = model.importer
        model.start()
        importer.openFolder(folder.deletingLastPathComponent().deletingLastPathComponent())
        try await until { importer.phase == .ready }
        #expect(importer.allCount == 0 && importer.lockedCount == 4)
        purchases.get(.unlock, in: nil)
        try await until { importer.allCount == 4 }
        #expect(importer.lockedCount == 0)
        importer.isOpen = false
        await model.shutDown()
    }

    /// To look at. Only with `PICTURES=<folder> swift test --filter PurchaseTests`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PICTURES"] != nil)) func eachStage() async throws {
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PICTURES"]!, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for stage in ["new", "running", "ending", "over", "bought", "offline"] {
            Storage.defaults.removeObject(forKey: "access")
            let (purchases, _) = try await ready(stage)
            for isDark in [false, true] {
                let host = NSHostingView(rootView: OfferView(purchases: purchases, camera: stage == "running" ? nil : "Canon EOS R5").frame(width: 520))
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
                window.contentView = host
                try await Task.sleep(for: .milliseconds(300))
                let whole = try #require(window.contentView?.superview), picture = try #require(whole.bitmapImageRepForCachingDisplay(in: whole.bounds))
                whole.cacheDisplay(in: whole.bounds, to: picture)
                try #require(picture.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("\(stage)-\(isDark ? "dark" : "light").png"))
            }
        }
    }
}
