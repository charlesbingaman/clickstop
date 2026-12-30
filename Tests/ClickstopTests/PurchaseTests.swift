import AppKit
import CameraSimulator
import Foundation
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
        #expect(!model.purchases.isLimited && model.purchases.isOpen && model.purchases.timeLeft == nil && model.purchases.importLimit == nil)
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

    @Test func afterTheTrialOnlyBuyingOpensIt() async throws {
        let (purchases, _) = try await ready("over"), model = ShootingModel(purchases: purchases)
        model.start()
        model.startDemo(with: camera())
        #expect(model.heldCamera != nil && !model.isConnected)
        purchases.get(.trial, in: nil)
        try await until { purchases.note != nil }
        #expect(!purchases.isOpen, "It can be used once")
        purchases.get(.unlock, in: nil)
        try await until { model.isConnected }
        #expect(purchases.stage == .bought && purchases.note == nil)
        await model.shutDown()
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
        #expect(!purchases.isOpen && model.isConnected, "What is connected stays connected")
        await model.shutDown()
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

    /// Photos from the trial can be imported after it, and later ones are counted and never hidden.
    @Test func theImportKnowsWhichPhotosAreLater() async throws {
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
        #expect(importer.allCount == 2 && importer.lockedCount == 2)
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
