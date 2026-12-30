import AppKit
import SwiftUI
import Words

/// Darkens and reddens whole displays, so that eyes stay used to the dark. The Mac itself puts the colors back when the app
/// ends, even by a crash.
@MainActor
final class NightMode: ObservableObject {
    struct Look: Codable, Equatable {
        /// Never so dark that the way back cannot be seen.
        static let darkest = 0.15
        var brightness = 0.4
        var redness = 0.85
        var coversAllDisplays = true

        /// How much of each color is left.
        var levels: (red: Double, green: Double, blue: Double) {
            let light = min(max(brightness, Self.darkest), 1), other = light * (1 - min(max(redness, 0), 1))
            return (light, other, other)
        }
    }

    private static let key = "nightMode"

    @Published var look: Look {
        didSet {
            if let data = try? JSONEncoder().encode(look) { Storage.defaults.set(data, forKey: Self.key) }
            apply()
        }
    }
    /// Always off when the app starts.
    @Published var isOn = false { didSet { if isOn != oldValue { isOn ? begin() : end() } } }

    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    init() {
        look = Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Look.self, from: $0) } ?? Look()
    }

    private func begin() {
        // The Mac forgets the colors when displays sleep, change or are plugged in, and the window can move to another one.
        let workspace = NSWorkspace.shared.notificationCenter
        for (center, name) in [(workspace, NSWorkspace.screensDidWakeNotification), (workspace, NSWorkspace.didWakeNotification),
                               (.default, NSApplication.didChangeScreenParametersNotification), (.default, NSWindow.didChangeScreenNotification)] {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply() }
            }))
        }
        apply()
    }

    private func end() {
        observers.forEach { $0.removeObserver($1) }
        observers = []
        CGDisplayRestoreColorSyncSettings()
    }

    private func apply() {
        guard isOn else { return }
        CGDisplayRestoreColorSyncSettings()
        let own = (NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain })?.screen ?? .main
        let levels = look.levels
        for screen in look.coversAllDisplays ? NSScreen.screens : [own].compactMap({ $0 }) {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey(loc("NSScreenNumber"))] as? NSNumber else { continue }
            CGSetDisplayTransferByFormula(number.uint32Value, 0, Float(levels.red), 1, 0, Float(levels.green), 1, 0, Float(levels.blue), 1)
        }
    }
}

struct NightRows: View {
    @ObservedObject var night: NightMode

    var body: some View {
        Toggle("Night Mode", isOn: $night.isOn)
        if night.isOn {
            Slider(value: $night.look.brightness, in: NightMode.Look.darkest...1) { Text("Brightness") }
            Slider(value: $night.look.redness, in: 0...1) { Text("Red") }
            if NSScreen.screens.count > 1 { Toggle("All displays, the client\u{2019}s too", isOn: $night.look.coversAllDisplays) }
        }
        Text("Darkens and reddens everything on the display, photos too. Judge exposure by the histogram meanwhile.")
            .font(.callout).foregroundStyle(.secondary)
    }
}

/// What the moon in the toolbar opens.
struct NightPanel: View {
    let night: NightMode

    var body: some View {
        Form { Section { NightRows(night: night) } }
            .formStyle(.grouped)
            .frame(width: 340)
            .fixedSize(horizontal: false, vertical: true)
    }
}
