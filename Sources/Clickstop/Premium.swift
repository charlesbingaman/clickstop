import Shortcuts
import SwiftUI
import Words

/// After the trial, Clickstop goes on for free with the live view and the camera's controls. Everything else says that it needs
/// Clickstop Premium: a small label where there is room for a word, and a star on a button without words. Nobody sees either
/// during the trial, or after buying.
enum Premium {
    static let name = loc("Clickstop Premium")
    /// Where a feature says why it does nothing.
    static let needed = loc("Needs Clickstop Premium")
}

extension KeyCommand {
    /// Whether the free version leaves it out. This is the one list for menus, keys, buttons, the command bar and scripts.
    /// - Parameter isPhoto: whether it would do something to a photo that is on this Mac, which stays free.
    func needsPremium(isPhoto: Bool) -> Bool {
        if Self.setups.contains(self) { return true }
        return switch self {
        // One camera, one photo after the other.
        case .series, .recordMovie, .recordLiveView, .nextCamera, .allCameras: true
        // What helps to judge the live view.
        case .histogram, .nextScope, .highlights, .shadows, .overlays, .nextGrid, .assistants, .inspector: !isPhoto
        case .falseColor, .mono, .peaking, .pictureOverlay, .mirror, .ownLines, .neutral: true
        // Photos stay on the card, so there is nothing to file.
        case .newShoot, .newSet, .changeSet, .barcodes, .importPhotos, .importFolder, .addFolder: true
        // Marks, sliders and export of photos stay free. This one is about the shoot.
        case .combine: true
        case .onSet, .watchSet, .useReference, .flipReference, .findFlaws, .voice, .saveSetup, .clientDisplay, .shareWithClient, .phoneRemote: true
        default: false
        }
    }
}

/// The label.
struct PremiumLabel: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "star.fill").font(.system(size: 8, weight: .bold))
            Text("Premium").font(Theme.text(11, .semibold))
        }
        .foregroundStyle(Theme.onAccent)
        .padding(.horizontal, 7).frame(height: 18)
        .background(Theme.accent, in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Premium")
    }
}

/// The same for a button that has only a symbol. Words of a size that can be read would be wider than the button.
struct PremiumStar: View {
    var body: some View {
        Image(systemName: "star.fill").font(.system(size: 7, weight: .bold))
            .foregroundStyle(Theme.onAccent)
            .frame(width: 13, height: 13)
            .background(Theme.accent, in: Circle())
            .accessibilityHidden(true)
    }
}

extension View {
    func premiumStar(_ isShown: Bool = true, x: CGFloat = 7, y: CGFloat = -6) -> some View {
        overlay(alignment: .topTrailing) { if isShown { PremiumStar().offset(x: x, y: y) } }
    }
}

/// A button of the toolbar, or in the free version one with a star in its place that says what it needs.
struct PremiumGate<Content: View>: View {
    @ObservedObject var purchases: Purchases
    let title: String
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        if purchases.isBasic {
            Button { purchases.offer() } label: {
                Label { Text(title) } icon: { Image(systemName: symbol).frame(width: 22).premiumStar() }
            }
            .help("\(title). \(Premium.needed)")
            .accessibilityLabel(loc("\(title), Premium"))
        } else {
            content()
        }
    }
}

/// Says in place of something what Premium would bring there.
struct PremiumNote: View {
    let purchases: Purchases
    let text: String
    /// In a narrow place, with everything below each other.
    var isTall = false

    var body: some View {
        let arrangement = isTall ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        arrangement {
            PremiumLabel()
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(isTall ? .center : .leading).fixedSize(horizontal: false, vertical: true)
                // Asked for its smallest size, it would be a column of single letters, higher than any window.
                .frame(minWidth: isTall ? 110 : 160, alignment: isTall ? .center : .leading)
            Button("Get Premium\u{2026}", action: purchases.offer).buttonStyle(.keyed(.bordered)).fixedSize()
        }
        .font(Theme.text(13))
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// Above a page of Settings or a list whose contents do nothing in the free version.
    func premiumNote(_ purchases: Purchases, _ text: String) -> some View { modifier(NoteAbove(purchases: purchases, text: text)) }
}

private struct NoteAbove: ViewModifier {
    @ObservedObject var purchases: Purchases
    let text: String

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            if purchases.isBasic {
                PremiumNote(purchases: purchases, text: text)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.panel)
                Divider()
            }
            content
        }
    }
}
