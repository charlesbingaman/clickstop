import StoreKit
import StoreKitTest
import Trial
import XCTest
@testable import ShopHost

/// The real StoreKit, with Apple's test in place of the App Store.
@MainActor final class ShopTests: XCTestCase {
    private var session: SKTestSession!
    private let shop = AppStoreShop()

    override func setUp() async throws {
        UserDefaults.standard.removeObject(forKey: "access")
        let file = try XCTUnwrap(Bundle(for: ShopTests.self).url(forResource: "Clickstop", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: file)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
    }

    override func tearDown() async throws { session.clearTransactions() }

    private func until(_ isDone: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await isDone() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("It took too long")
    }

    func testThePriceComesFromTheStore() async {
        let price = await shop.price()
        XCTAssertEqual(price, "$19.99")
    }

    func testNothingIsBoughtAtFirst() async {
        let answer = await shop.answer()
        XCTAssertEqual(answer, Access.Answer())
    }

    func testTheTrialBeginsNow() async throws {
        let result = try await shop.get(.trial, in: NSApp.windows.first)
        XCTAssertEqual(result, .done)
        let answer = await shop.answer(), began = try XCTUnwrap(answer.trialBegan)
        XCTAssertLessThan(abs(began.timeIntervalSinceNow), 60)
        XCTAssertFalse(answer.isBought)
    }

    func testTheTrialCannotBeginAgain() async throws {
        _ = try await shop.get(.trial, in: NSApp.windows.first)
        let first = await shop.answer().trialBegan
        try await Task.sleep(for: .seconds(2))
        _ = try? await shop.get(.trial, in: NSApp.windows.first)
        let second = await shop.answer().trialBegan
        XCTAssertNotNil(first)
        XCTAssertEqual(first, second)
    }

    func testBuyingAndGivingBack() async throws {
        let result = try await shop.get(.unlock, in: NSApp.windows.first)
        XCTAssertEqual(result, .done)
        var answer = await shop.answer()
        XCTAssertTrue(answer.isBought)
        let bought = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == ShopItem.unlock.rawValue })
        try session.refundTransaction(identifier: bought.identifier)
        try await until { await !shop.answer().isBought }
        answer = await shop.answer()
        XCTAssertTrue(answer.isRefunded)
    }

    func testTheAppOpensByItselfWhenItIsBoughtElsewhere() async throws {
        let purchases = Purchases(shop: shop)
        var hasOpened = false
        purchases.onOpen = { hasOpened = true }
        purchases.begin {}
        try await until { purchases.price != nil }
        XCTAssertEqual(purchases.stage, .notStarted)
        _ = try await session.buyProduct(identifier: ShopItem.unlock.rawValue, options: [])
        try await until { purchases.stage == .bought }
        XCTAssertTrue(hasOpened)
        purchases.stop()
    }

    func testAParentHasToAllowIt() async throws {
        session.askToBuyEnabled = true
        let purchases = Purchases(shop: shop)
        purchases.begin {}
        try await until { purchases.price != nil }
        purchases.get(.unlock, in: NSApp.windows.first)
        try await until { purchases.note != nil }
        XCTAssertFalse(purchases.isOpen)
        let waiting = try XCTUnwrap(session.allTransactions().first)
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        try await until { purchases.stage == .bought }
        purchases.stop()
    }
}
