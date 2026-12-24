import AppKit
import Looks
import SwiftUI

/// How the app looks, kept between launches.
@MainActor
final class LookBook: ObservableObject {
    private static let key = "look"

    @Published var look: Look {
        didSet {
            guard look != oldValue else { return }
            save()
            if look.appearance != oldValue.appearance { apply() }
        }
    }

    init() {
        if let saved = Storage.defaults.data(forKey: Self.key), let look = try? JSONDecoder().decode(Look.self, from: saved) {
            self.look = look
        } else {
            look = Look()
            // The app was dark only before. Whoever has used it is not to find it light after an update.
            if Self.wasUsed { look.appearance = .dark }
            save()
        }
    }

    /// Whether an older version has left anything behind, if only the place of its window.
    private static var wasUsed: Bool {
        guard let name = Bundle.main.bundleIdentifier else { return false }
        return UserDefaults.standard.persistentDomain(forName: name)?.isEmpty == false
    }

    private func save() {
        if let data = try? JSONEncoder().encode(look) { Storage.defaults.set(data, forKey: Self.key) }
    }

    /// For the whole app, so that sheets, menus and Settings follow too.
    func apply() {
        NSApp?.appearance = switch look.appearance {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark, .black: NSAppearance(named: .darkAqua)
        }
    }

    /// Everything but light or dark, which is not a matter of taste alone.
    func reset() {
        var new = Look()
        (new.appearance, new.darkIsBlack) = (look.appearance, look.darkIsBlack)
        look = new
    }

    var isStandard: Bool {
        var plain = Look()
        (plain.appearance, plain.darkIsBlack) = (look.appearance, look.darkIsBlack)
        return look == plain
    }
}

/// What a view needs to draw itself in the chosen look, for the part of the app that it is in.
struct Looked: Equatable {
    let look: Look
    let place: Look.Place
    let isDark: Bool
    let isStrong: Bool
    let isBesidePhoto: Bool
    let glass: Look.Glass
    /// Whether it is dark only because it lies on clear glass.
    let isTurned: Bool
    let tones: Tones

    init(_ look: Look = Look(), in place: Look.Place = .shooting, isDark: Bool = true, isStrong: Bool = false, isBesidePhoto: Bool = false, glass: Look.Glass? = nil,
         isTurned: Bool = false) {
        (self.look, self.place, self.isDark, self.isStrong, self.isBesidePhoto, self.isTurned) = (look, place, isDark, isStrong, isBesidePhoto, isTurned)
        self.glass = glass ?? look.glass
        tones = Tones(look, in: place, isDark: isDark, isStrong: isStrong, isBesidePhoto: isBesidePhoto)
    }

    /// For a drawing, which takes only plain colors.
    subscript(role: Tones.Role) -> Color { Color(tones[role]) }

    var besidePhoto: Looked { isBesidePhoto ? self : Looked(look, in: place, isDark: isDark, isStrong: isStrong, isBesidePhoto: true, glass: glass, isTurned: isTurned) }

    /// For what lies on the glass itself.
    var onGlass: Looked { glass == .clear && !isDark ? turned(true) : self }

    /// For what opens from the glass and has a ground of its own.
    var offGlass: Looked { isTurned ? turned(false) : self }

    private func turned(_ isTurned: Bool) -> Looked {
        Looked(look, in: place, isDark: isTurned, isStrong: isStrong, isBesidePhoto: isBesidePhoto, glass: glass, isTurned: isTurned)
    }

    static let standard = Looked()
    static let standardLight = Looked(isDark: false)
}

private struct LookedKey: EnvironmentKey {
    static let defaultValue: Looked? = nil
}

extension EnvironmentValues {
    var looked: Looked {
        // The Mac draws the symbol of a menu without the look around it, and white on light gray it could not be seen.
        get { self[LookedKey.self] ?? (colorScheme == .dark ? .standard : .standardLight) }
        set { self[LookedKey.self] = newValue }
    }
}

extension Color {
    init(_ shade: Shade) { self.init(.sRGB, red: shade.red, green: shade.green, blue: shade.blue) }
}

private struct Dressed: ViewModifier {
    @ObservedObject var looks: LookBook
    let place: Look.Place
    let isBesidePhoto: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var isOpaque

    func body(content: Content) -> some View {
        // The Mac's own settings for contrast and transparency count more than what was chosen here.
        content.environment(\.looked, Looked(looks.look, in: place, isDark: scheme == .dark, isStrong: contrast == .increased, isBesidePhoto: isBesidePhoto,
                                             glass: isOpaque ? .solid : nil))
    }
}

extension View {
    /// Gives a part of the app its colors. Around everything else, so that the background gets them too.
    func dressed(_ looks: LookBook, in place: Look.Place, isBesidePhoto: Bool = false) -> some View {
        modifier(Dressed(looks: looks, place: place, isBesidePhoto: isBesidePhoto))
    }

    /// For panels next to a large photo, which match a strong color around it.
    func besidePhoto() -> some View { transformEnvironment(\.looked) { $0 = $0.besidePhoto } }
}
