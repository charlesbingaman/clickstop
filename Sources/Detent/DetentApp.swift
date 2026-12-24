import AppKit
import SwiftUI

@main
struct DetentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        // Otherwise the folder after --library counts as a document to open, and the app starts without a window.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
    }

    var body: some Scene {
        // Always the same name, also for a tryout: the Mac brings back open windows by name, and opens none if it is gone.
        Window("Shooting", id: "main") {
            ShootingView(model: delegate.model, settings: delegate.settings, input: delegate.input)
                .frame(minWidth: 1100, minHeight: 720)
                // Dark like other apps for looking at photos: a bright window changes how a photo is judged.
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1512, height: 945)
        .commands { AppMenus(model: delegate.model, settings: delegate.settings) }

        Settings {
            SettingsView(model: delegate.model, settings: delegate.settings)
        }

        Window("Client Display", id: "client") {
            ClientDisplay(model: delegate.model, settings: delegate.settings, client: delegate.model.client, desk: delegate.model.desk)
                .frame(minWidth: 480, minHeight: 320)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1080, height: 720)
        .windowStyle(.hiddenTitleBar)
        .commandsRemoved()

        Window("Activity Log", id: "activity") {
            ActivityView(log: delegate.model.log) { delegate.model.summary }
        }
        .defaultSize(width: 760, height: 520)
        .commandsRemoved()

        Window("Keyboard Shortcuts", id: "shortcuts") {
            ShortcutList(settings: delegate.settings)
        }
        .windowResizability(.contentSize)
        .commandsRemoved()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ShootingModel()
    let settings = ScreenSettings()
    let input = InputMonitor()
    private var isEnding = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        model.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isEnding else { return .terminateLater }
        let left = model.photosOnlyInCamera
        if left > 0, !shouldQuit(without: left) { return .terminateCancel }
        isEnding = true
        settings.night.isOn = false
        Task {
            await model.saveLastPhotos()
            // Give the camera a moment to be released, but never hang on quit.
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await self.model.shutDown() }
                group.addTask { try? await Task.sleep(for: .seconds(3)) }
                await group.next()
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    private func shouldQuit(without photos: Int) -> Bool {
        let alert = NSAlert()
        alert.messageText = photos == 1 ? "1 photo isn\u{2019}t on the Mac yet" : "\(photos) photos aren\u{2019}t on the Mac yet"
        alert.informativeText = "Connect the camera again, and Detent copies them. If you quit now, bring them over later with Import from Camera."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway")
        return alert.runModal() == .alertSecondButtonReturn
    }
}
