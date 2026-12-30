import SwiftUI
import Trial
import Words

/// Says what the trial is, or that it has ended, and sells Clickstop Premium. It stands in place of the live view when a camera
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
        case .ended: loc("Get Clickstop Premium")
        case .bought: loc("Clickstop Premium Is Yours")
        }
    }

    private var cost: String { purchases.price.map { loc("one payment of \($0)") } ?? loc("one payment") }

    private var text: String {
        switch purchases.stage {
        case .notStarted:
            (camera.map { loc("\($0) is ready. ") } ?? "") + loc("Use all of Clickstop Premium with your own camera for \(days) days. To keep all of it after that, it is \(cost). The trial costs nothing, ends by itself, and is not a subscription.")
        case .trial: loc("\(purchases.timeLeft ?? ""). To keep everything after that, it is \(cost). It is not a subscription.")
        case .overtime: loc("Your trial has ended, but nobody interrupts a shoot: this one goes on until you disconnect the camera or quit Clickstop. To keep everything after that, it is \(cost).")
        case .ended: loc("Your free trial has ended. Clickstop goes on for free with the live view and the camera\u{2019}s controls. Premium brings back the rest with \(cost). It is not a subscription.")
        case .bought: loc("Thank you. Everything is unlocked, on every Mac with your Apple Account.")
        }
    }

    private var steps: [CameraSearch.Step] {
        let isOver = purchases.isBasic
        return [
            .init(symbol: "camera", title: isOver ? loc("Free", "price") : loc("Free after the trial"),
                  text: loc("The live view, focus, all camera settings and the shutter. New photos stay on the camera\u{2019}s card.")),
            .init(symbol: "photo.on.rectangle.angled", title: loc("Always yours"), text: loc("Every photo that is in your library, with stars, adjusting, export and Lightroom.")),
            .init(symbol: "star.fill", title: isOver ? loc("With Premium") : loc("Then only with Premium"),
                  text: loc("Each new photo saved on this Mac and named, import, shoots, series, assistants on the live view, voice control, client screen and phone remote.")),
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
                    unlock.buttonStyle(.keyed(.bordered))
                    Button("Start Free Trial") { purchases.get(.trial, in: window) }.buttonStyle(.keyed(.borderedProminent))
                } else {
                    unlock.buttonStyle(.keyed(.borderedProminent))
                }
            }
            .controlSize(.large)
            .disabled(purchases.price == nil || purchases.isBusy)
        }
        // Apple wants a way back to what was bought before.
        Button("Restore Purchase", action: purchases.restore).buttonStyle(.keyed(.link)).disabled(purchases.isBusy)
    }

    private var unlock: some View {
        Button(purchases.price.map { loc("Get Premium for \($0)") } ?? loc("Get Premium")) { purchases.get(.unlock, in: window) }
    }
}

/// How long the trial still runs, where people look before they shoot and never while they do.
struct TrialNote: View {
    @ObservedObject var purchases: Purchases
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if purchases.isBasic {
            PremiumNote(purchases: purchases, text: loc("Your trial has ended. The live view and the camera\u{2019}s controls stay free. New photos stay on the camera\u{2019}s card."), isTall: true).frame(maxWidth: 420)
        } else if let left = purchases.timeLeft {
            HStack(spacing: 8) {
                Text(left).foregroundStyle(.secondary)
                Button("Get Premium\u{2026}") { openWindow(id: Purchases.window) }.buttonStyle(.keyed(.link))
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
            Button(title, systemImage: purchases.stage == .bought ? "checkmark.seal" : "star") { openWindow(id: Purchases.window) }
        }
    }

    private var title: String {
        switch purchases.stage {
        case .notStarted: loc("Start Free Trial\u{2026}")
        case .trial: loc("Get Clickstop Premium (\(purchases.daysLeft == 1 ? loc("1 Day") : loc("\(purchases.daysLeft ?? 0) Days")) Left)\u{2026}")
        case .overtime, .ended: loc("Get Clickstop Premium\u{2026}")
        case .bought: loc("You Have Clickstop Premium")
        }
    }
}
