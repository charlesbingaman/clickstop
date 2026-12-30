import AppKit
import StoreKit
import Trial
import Words

/// Where the trial and the full version come from: the App Store, or a stand-in to try out what the app says.
protocol Shop: Sendable {
    /// What the App Store on this Mac knows. It needs no internet for that.
    func answer() async -> Access.Answer
    /// The price as this country writes it. Nil if the App Store does not sell it, or cannot be reached.
    func price() async -> String?
    @MainActor func get(_ item: ShopItem, in window: NSWindow?) async throws -> ShopResult
    /// Asks the App Store anew, which wants the password.
    func restore() async throws
    /// Says that something has changed elsewhere: bought on another Mac, allowed by a parent, or given back.
    var changes: AsyncStream<Void> { get }
}

/// The identifiers in App Store Connect. They can never be used for anything else, so they never change.
enum ShopItem: String, CaseIterable {
    /// Costs nothing. Apple wants a trial of an app without a subscription to be an item of its own, named "14-day Trial".
    case trial = "app.clickstop.Clickstop.trial14"
    case unlock = "app.clickstop.Clickstop.unlock"
}

enum ShopResult: Equatable {
    /// What was bought comes along: for a moment after it, the App Store's own list does not have it yet.
    case done(Access.Answer)
    case waiting, cancelled
}

/// Whether the trial runs, has ended, or is over because Clickstop was bought. Only the version from the App Store has any
/// limits: without a shop everything is open.
@MainActor
final class Purchases: ObservableObject {
    /// The name of its window.
    static let window = "purchase"
    private static let key = "access"

    @Published private(set) var stage: Access.Stage
    @Published private(set) var price: String?
    /// The App Store was asked for the price and has not given one.
    @Published private(set) var isOffline = false
    @Published private(set) var isBusy = false
    /// What went wrong, or what it is waiting for.
    @Published private(set) var note: String?
    /// The simulated camera counts as a real one, to try out what happens without a trial.
    let holdsDemo: Bool
    /// The copy of the app for practice has everything, but only a simulated camera.
    private let isPractice: Bool
    /// Called when everything may be used.
    var onOpen: () -> Void = {}
    /// Called when only the free version is left.
    var onBasic: () -> Void = {}
    /// Whether someone is at work, so that nothing may be switched off now.
    var isAtWork: () -> Bool = { false }
    /// Opens the window that sells it.
    var offer: () -> Void = {}

    private let shop: (any Shop)?
    private let began: Date
    private let now: () -> Date
    private var access: Access {
        didSet { if access != oldValue { Storage.defaults.set(try? JSONEncoder().encode(access), forKey: Self.key) } }
    }
    private var tasks: [Task<Void, Never>] = []

    /// - Parameter now: the clock, which a test can turn.
    init(shop: (any Shop)? = nil, holdsDemo: Bool = false, isPractice: Bool = false, now: @escaping () -> Date = Date.init) {
        (self.shop, self.holdsDemo, self.isPractice, self.now, began) = (shop, holdsDemo, isPractice, now, now())
        access = shop == nil ? Access() : Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Access.self, from: $0) } ?? Access()
        stage = .bought
        look()
    }

    static func usual() -> Purchases {
#if APPSTORE
        return Purchases(shop: AppStoreShop(), isPractice: Storage.isTryout)
#else
        // To look at the trial without the App Store: --demo --trial new, running, ending, over, bought or offline.
        let arguments = Sandbox.arguments
        guard let index = arguments.firstIndex(of: "--trial"), arguments.indices.contains(index + 1), let shop = PretendShop(arguments[index + 1]) else { return Purchases() }
        return Purchases(shop: shop, holdsDemo: true)
#endif
    }

    /// Whether there is anything to buy.
    var isLimited: Bool { shop != nil }
    var isOpen: Bool { stage.isOpen }
    /// The free version: the live view, the camera's controls and the photos from before.
    var isBasic: Bool { if case .ended = stage { !isPractice } else { false } }
    var daysLeft: Int? {
        guard isLimited, case .trial(let end) = stage else { return nil }
        return Access.daysLeft(until: end, at: now())
    }
    /// In words, for menus and beside the button.
    var timeLeft: String? { daysLeft.map { $0 == 1 ? loc("Last day of your free trial") : loc("\($0) days left in your free trial") } }

    /// For what only the full version does.
    /// - Returns: false in the free version, and then its window opens.
    func allows() -> Bool {
        if isBasic { offer() }
        return !isBasic
    }

    /// - Parameter go: called once it is known whether a camera may be connected. At once if that was known the last time.
    func begin(then go: @escaping () -> Void) {
        guard let shop else { return go() }
        tasks.append(Task { [weak self] in
            for await _ in shop.changes { await self?.ask() }
        })
        tasks.append(Task { [weak self] in
            // The trial can end while the app is open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                self?.look()
            }
        })
        let first = Task { await ask() }
        if isOpen { go() } else {
            var hasGone = false
            func once() {
                guard !hasGone else { return }
                hasGone = true
                go()
            }
            Task { await first.value; once() }
            // Nobody waits for an App Store that says nothing.
            Task { try? await Task.sleep(for: .seconds(5)); once() }
        }
        Task { await askPrice() }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
    }

    /// Looks at the clock.
    func look() {
        let new = shop == nil ? .bought : access.stage(at: now(), since: began)
        guard new != stage else { return }
        // Nothing is switched off under someone's hands: a camera that is connected goes on until it is not.
        if case .ended(let end) = new, isOpen, isAtWork() {
            if case .trial = stage { stage = .overtime(until: end) }
            return
        }
        let wasOpen = isOpen, wasBasic = isBasic
        stage = new
        if isOpen, !wasOpen { onOpen() }
        if isBasic, !wasBasic { onBasic() }
    }

    private func ask() async {
        guard let shop else { return }
        hear(await shop.answer())
    }

    private func hear(_ answer: Access.Answer) {
        access = access.hearing(answer, at: now())
        look()
        if stage == .bought { note = nil }
    }

    func askPrice() async {
        guard let shop, price == nil else { return }
        let new = await shop.price()
        (price, isOffline) = (new, new == nil)
    }

    func get(_ item: ShopItem, in window: NSWindow?) {
        work { [self] shop in
            switch try await shop.get(item, in: window) {
            case .done(let answer):
                hear(answer)
                if case .ended(let end) = stage, item == .trial {
                    note = loc("Your trial with this Apple Account ended on \(end.formatted(date: .long, time: .omitted)). It can be used once.")
                }
            case .waiting: note = loc("Waiting for approval. Clickstop opens by itself as soon as it is given.")
            case .cancelled: break
            }
        }
    }

    func restore() {
        work { [self] shop in
            try await shop.restore()
            await ask()
            if stage != .bought { note = loc("The App Store has no purchase of Clickstop Premium for this Apple Account.") }
        }
    }

    private func work(_ body: @escaping (any Shop) async throws -> Void) {
        guard let shop, !isBusy else { return }
        (isBusy, note) = (true, nil)
        Task {
            defer { isBusy = false }
            do { try await body(shop) } catch StoreKitError.userCancelled {} catch { note = loc("The App Store could not do that. \(error.localizedDescription)") }
        }
    }
}

/// Apple's App Store. macOS speaks to it, not Clickstop.
struct AppStoreShop: Shop {
    struct Unavailable: LocalizedError {
        var errorDescription: String? { loc("Check the internet connection and try again.") }
    }

    func answer() async -> Access.Answer {
        var answer = Access.Answer()
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result { Self.add(transaction, to: &answer) }
        }
        if !answer.isBought, case .verified(let last)? = await Transaction.latest(for: ShopItem.unlock.rawValue) { answer.isRefunded = last.revocationDate != nil }
        return answer
    }

    private static func add(_ transaction: Transaction, to answer: inout Access.Answer) {
        switch ShopItem(rawValue: transaction.productID) {
        case .trial: answer.trialBegan = transaction.originalPurchaseDate
        case .unlock: answer.isBought = true
        case nil: break
        }
    }

    func price() async -> String? { try? await product(.unlock).displayPrice }

    private func product(_ item: ShopItem) async throws -> Product {
        guard let product = try await Product.products(for: [item.rawValue]).first else { throw Unavailable() }
        return product
    }

    @MainActor func get(_ item: ShopItem, in window: NSWindow?) async throws -> ShopResult {
        let product = try await product(item), result: Product.PurchaseResult
        if #available(macOS 15.2, *), let window { result = try await product.purchase(confirmIn: window) } else { result = try await product.purchase() }
        switch result {
        case .success(let result):
            let transaction = try result.payloadValue
            await transaction.finish()
            var answer = Access.Answer()
            Self.add(transaction, to: &answer)
            return .done(answer)
        case .pending: return .waiting
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }

    func restore() async throws { try await AppStore.sync() }

    var changes: AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await result in Transaction.updates {
                    if case .verified(let transaction) = result { await transaction.finish() }
                    continuation.yield()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

#if !APPSTORE
/// Sells nothing. For tests, and to look at each stage. The App Store build does not have it.
actor PretendShop: Shop {
    private var known: Access.Answer
    private let cost: String?
    /// What it answers next in place of selling.
    private var result: ShopResult?

    init(_ answer: Access.Answer, price: String? = "$19.99") { (known, cost) = (answer, price) }

    init?(_ stage: String) {
        func began(_ days: Double) -> Access.Answer { .init(trialBegan: Date(timeIntervalSinceNow: -days * 86_400)) }
        switch stage {
        case "new": self.init(Access.Answer())
        case "running": self.init(began(5.5))
        case "ending": self.init(began(13.5))
        case "over": self.init(began(20))
        case "bought": self.init(.init(isBought: true))
        case "offline": self.init(.init(), price: nil)
        default: return nil
        }
    }

    func answer() -> Access.Answer { known }
    func price() -> String? { cost }
    func answers(_ result: ShopResult) { self.result = result }

    @MainActor func get(_ item: ShopItem, in window: NSWindow?) async throws -> ShopResult { try await sell(item) }

    private func sell(_ item: ShopItem) throws -> ShopResult {
        guard cost != nil else { throw AppStoreShop.Unavailable() }
        if let result { return result }
        if item == .unlock { known.isBought = true } else if known.trialBegan == nil { known.trialBegan = Date() }
        return .done(known)
    }

    func restore() {}
    nonisolated var changes: AsyncStream<Void> { AsyncStream { $0.finish() } }
}
#endif
