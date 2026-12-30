import SwiftUI
import Trial
import Words

/// Says what the trial is, or that it has ended, and sells the full version. It stands in place of the live view when a camera
/// has to wait for it, and in a window of its own that the Clickstop menu opens.
struct OfferView: View {
    @ObservedObject var purchases: Purchases
    /// The camera that waits.
    var camera: String?
    @ViewState private var window: NSWindow?

    private var days: Int { Access.days }

    private var title: String {
        switch purchases.stage {
        case .notStarted: loc("Try Clickstop Free for \(days) Days")
        case .trial, .overtime: loc("Your Free Trial")
        case .ended: loc("Your Free Trial Has Ended")
        case .bought: loc("Clickstop Is Yours")
        }
    }

    private var cost: String { purchases.price.map { loc("one payment of \($0)") } ?? loc("one payment") }

    private var text: String {
        switch purchases.stage {
        case .notStarted:
            (camera.map { loc("\($0) is ready. ") } ?? "") + loc("Use everything with your own camera for \(days) days. To go on after that, it is \(cost). The trial costs nothing, ends by itself, and is not a subscription.")
        case .trial: loc("\(purchases.timeLeft ?? ""). To go on after that, it is \(cost). It is not a subscription.")
        case .overtime: loc("Your trial has ended, but nobody interrupts a shoot: this one goes on until you quit Clickstop. After that, it is \(cost).")
        case .ended: (camera.map { loc("\($0) is connected and waits. ") } ?? "") + loc("To go on shooting, unlock Clickstop with \(cost). It is not a subscription.")
        case .bought: loc("Thank you. Everything is unlocked, on every Mac with your Apple Account.")
        }
    }

    private var steps: [CameraSearch.Step] {
        let isOver = if case .ended = purchases.stage { true } else { false }
        return [
            .init(symbol: "photo.on.rectangle.angled", title: isOver ? loc("Still yours") : loc("What stays when the trial ends"),
                  text: loc("Every photo you have taken, with the library, stars, adjusting, export and Lightroom. Photos from the trial can still be imported from the card, with a card reader.")),
            .init(symbol: "lock", title: isOver ? loc("Needs the full version") : loc("What then needs the full version"), text: loc("Controlling a camera, and importing photos that were taken later.")),
        ]
    }

    var body: some View {
        VStack(spacing: 14) {
            ClickstopMark().frame(width: 52, height: 52).accessibilityHidden(true)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420).fixedSize(horizontal: false, vertical: true)
            if purchases.stage != .bought {
                ConnectionSteps(steps: steps).padding(.top, 10)
                buttons.padding(.top, 12)
            }
            if let note = purchases.note {
                Text(note).font(.callout).multilineTextAlignment(.center).frame(maxWidth: 420).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(WindowFinder { window = $0 })
        .task { await purchases.askPrice() }
    }

    @ViewBuilder private var buttons: some View {
        if purchases.isOffline {
            Label("The App Store cannot be reached. Check the internet connection.", systemImage: "wifi.exclamationmark").foregroundStyle(Theme.alert)
            Button("Try Again") { Task { await purchases.askPrice() } }.controlSize(.large)
        } else {
            HStack(spacing: 12) {
                if purchases.stage == .notStarted {
                    unlock.buttonStyle(.bordered)
                    Button("Start Free Trial") { purchases.get(.trial, in: window) }.buttonStyle(.borderedProminent)
                } else {
                    unlock.buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.large)
            .disabled(purchases.price == nil || purchases.isBusy)
        }
        // Apple wants a way back to what was bought before.
        Button("Restore Purchase", action: purchases.restore).buttonStyle(.link).disabled(purchases.isBusy)
    }

    private var unlock: some View {
        Button(purchases.price.map { loc("Unlock for \($0)") } ?? loc("Unlock")) { purchases.get(.unlock, in: window) }
    }
}

/// How long the trial still runs, where people look before they shoot and never while they do.
struct TrialNote: View {
    @ObservedObject var purchases: Purchases
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let left = purchases.timeLeft {
            HStack(spacing: 8) {
                Text(left).foregroundStyle(.secondary)
                Button("Unlock\u{2026}") { openWindow(id: Purchases.window) }.buttonStyle(.link)
            }
            .font(.callout)
        }
    }
}

/// In the Clickstop menu, where Mac apps have it.
struct PurchaseItem: View {
    @ObservedObject var purchases: Purchases
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if purchases.isLimited {
            Button(title, systemImage: purchases.stage == .bought ? "checkmark.seal" : "lock.open") { openWindow(id: Purchases.window) }
        }
    }

    private var title: String {
        switch purchases.stage {
        case .notStarted: loc("Start Free Trial\u{2026}")
        case .trial: loc("Unlock Clickstop (\(purchases.daysLeft == 1 ? loc("1 Day") : loc("\(purchases.daysLeft ?? 0) Days")) Left)\u{2026}")
        case .overtime, .ended: loc("Unlock Clickstop\u{2026}")
        case .bought: loc("Clickstop Is Unlocked")
        }
    }
}
