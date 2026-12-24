import AppKit
import SwiftUI

@main
struct DetentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window(InputMonitor.windowTitle, id: "main") {
            ShootingView(model: delegate.model, settings: delegate.settings, input: delegate.input)
                .frame(minWidth: 1100, minHeight: 720)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1512, height: 945)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Shoot") { delegate.model.shoots.isChoosing = true }
                    .keyboardShortcut("n")
                Button("Import from Camera…") { delegate.model.importer.isOpen = true }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            }
            CommandMenu("Camera") {
                Button("Use Demo Camera") { delegate.model.startDemo() }
                Button("Copy Timing Report") { delegate.model.copyReport() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView(model: delegate.model, settings: delegate.settings).preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ShootingModel()
    let settings = ScreenSettings()
    let input = InputMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        model.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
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
}
