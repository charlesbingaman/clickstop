import AppKit
import Automation
import SwiftUI

@main
struct ClickstopApp: App {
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
        }
        .defaultSize(width: 1512, height: 945)
        .commands { AppMenus(model: delegate.model, settings: delegate.settings) }

        Settings {
            SettingsView(model: delegate.model, settings: delegate.settings, events: delegate.automation.events)
        }

        Window("Client Display", id: "client") {
            ClientDisplay(model: delegate.model, settings: delegate.settings, client: delegate.model.client, desk: delegate.model.desk)
                .frame(minWidth: 480, minHeight: 320)
                .dressed(delegate.settings.looks, in: .photo)
                // Seen across a room, with nothing but the photo on it.
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1080, height: 720)
        .windowStyle(.hiddenTitleBar)
        .commandsRemoved()

        Window("Control from iPhone or iPad", id: PhoneRemote.window) {
            PhoneRemoteView(remote: delegate.model.phone)
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Window("Connect over Wi-Fi", id: WirelessCameras.window) {
            WirelessView(wireless: delegate.model.wireless)
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Window("Activity Log", id: "activity") {
            ActivityView(log: delegate.model.log) { delegate.model.summary }
        }
        .defaultSize(width: 760, height: 520)
        .commandsRemoved()

        Window("Clickstop Help", id: HelpDesk.window) {
            HelpWindow(help: delegate.settings.help, settings: delegate.settings)
        }
        .defaultSize(width: 1000, height: 760)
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
    /// First, because it looks whether anything was saved before.
    let settings = ScreenSettings()
    let model = ShootingModel()
    let input = InputMonitor()
    /// What Apple's Shortcuts and AppleScript talk to.
    private(set) lazy var automation = AutomationDesk(model, settings, input)
    private var isEnding = false

    /// Before there is a window, so that none opens in the wrong appearance.
    func applicationWillFinishLaunching(_ notification: Notification) { settings.looks.apply() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        input.settings = settings
        model.start()
        Scripted.app = automation
        settings.help.begin(model, settings, input)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isEnding else { return .terminateLater }
        let left = model.photosOnlyInCamera
        if left > 0 ? !shouldQuit(without: left) : model.moviesToCopy > 0 && !shouldQuit(whileCopying: model.moviesToCopy) { return .terminateCancel }
        isEnding = true
        Task {
            await model.saveLastPhotos()
            // The cable may have come out while the last photos were copied.
            let now = model.photosOnlyInCamera
            if now > left, !shouldQuit(without: now) {
                isEnding = false
                model.stay()
                return sender.reply(toApplicationShouldTerminate: false)
            }
            settings.night.isOn = false
            // Give the camera a moment to be released, but never hang on quit.
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await self.model.shutDown() }
                group.addTask { try? await Task.sleep(for: .seconds(3)) }
                await group.next()
                Storage.clearPractice()
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    private func shouldQuit(without photos: Int) -> Bool {
        shouldQuit(photos == 1 ? "1 photo isn\u{2019}t on the Mac yet" : "\(photos) photos aren\u{2019}t on the Mac yet",
                   "Connect the camera again, and Clickstop copies them. If you quit now, bring them over later with Import from Camera.")
    }

    private func shouldQuit(whileCopying movies: Int) -> Bool {
        shouldQuit(movies == 1 ? "A movie is still being copied" : "\(movies) movies are still being copied",
                   "Movies stay on the memory card in any case. If you quit now, bring them over later with Import from Camera or a card reader.")
    }

    private func shouldQuit(_ title: String, _ text: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        let cancel = alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway")
        // macOS gives a button of this name only the Escape key, and takes that away for Return.
        cancel.keyEquivalent = "\r"
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            cancel.performClick(nil)
            return nil
        }
        defer { if let escape { NSEvent.removeMonitor(escape) } }
        if alert.runModal() == .alertSecondButtonReturn { return true }
        // Closing the window is what asked. Without it, macOS would ask again and again.
        let main = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
        if main?.isVisible == false, main?.isMiniaturized == false { main?.makeKeyAndOrderFront(nil) }
        return false
    }
}
