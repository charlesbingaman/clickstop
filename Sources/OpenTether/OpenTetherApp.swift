import AppKit
import CanonPTP
import SwiftUI

@main
struct OpenTetherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("OpenTether", id: "main") {
            ShootingView(model: delegate.model)
                .frame(minWidth: 900, minHeight: 600)
                .preferredColorScheme(.dark)
        }
        .commands {
            CommandMenu("Camera") {
                Button("Use Demo Camera") { delegate.model.startDemo() }
                Button("Copy Timing Report") { delegate.model.copyReport() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView(model: delegate.model).preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ShootingModel()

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

struct ShootingView: View {
    @ObservedObject var model: ShootingModel

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Color.black
                if let frame = model.frame {
                    Image(decorative: frame, scale: 1).resizable().scaledToFit()
                } else {
                    Text(model.status).font(.title3).foregroundStyle(.secondary)
                }
            }
            .overlay(alignment: .bottom) {
                if let problem = model.problem {
                    Text(problem)
                        .padding(12)
                        .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                        .padding()
                }
            }
            ScrollView { panel.padding(20) }
                .frame(width: 300)
                .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.cameraName ?? "No camera").font(.headline)
                if let link = model.link, !link.isFast {
                    Label("Slow link: \(link.name). A USB 3 cable and port copy photos faster.", systemImage: "cable.connector")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            ForEach(CanonProperty.exposureControls, id: \.self) { ExposureControl(model: model, property: $0) }
            Button(action: model.takePhoto) {
                Text(model.isShooting ? "Shooting…" : "Take photo  (Space)")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.space, modifiers: [])
            .disabled(!model.isConnected || model.isShooting)
            if let photo = model.lastPhoto { LastPhoto(url: photo.url, preview: photo.preview) }
            TimingTable(timings: model.timings, copy: model.copyReport)
        }
    }
}

/// In the macOS 27 SDK `@State` is a macro whose plugin ships only with Xcode. Naming
/// the type picks the property wrapper, so Apple's Command Line Tools are enough.
private typealias ViewState<Value> = SwiftUI.State<Value>

/// Large step buttons for touch, and a letter key for the keyboard: the key alone
/// moves up the camera's list, and Shift with the key moves down.
private struct ExposureControl: View {
    @ObservedObject var model: ShootingModel
    let property: CanonProperty
    @ViewState private var isChoosing = false

    private var name: (title: String, key: KeyEquivalent) {
        switch property {
        case .shutterSpeed: return ("Shutter", "s")
        case .aperture: return ("Aperture", "a")
        case .iso: return ("ISO", "i")
        default: return ("Exposure compensation", "e")
        }
    }

    var body: some View {
        let choices = model.state.choices[property] ?? []
        let value = model.state.values[property]
        VStack(alignment: .leading, spacing: 6) {
            Text("\(name.title)  (\(String(name.key.character).uppercased()))").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                stepButton("minus", -1).keyboardShortcut(name.key, modifiers: .shift)
                valueButton(choices, value)
                stepButton("plus", 1).keyboardShortcut(name.key, modifiers: [])
            }
        }
        .disabled(choices.isEmpty)
    }

    /// A menu ignores its label's height on the Mac, so the list opens in a popover.
    private func valueButton(_ choices: [UInt32], _ value: UInt32?) -> some View {
        Button { isChoosing = true } label: {
            Text(value.map { ExposureLabel.text(for: $0, of: property) } ?? "–")
                .font(.title3.monospacedDigit())
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .popover(isPresented: $isChoosing, arrowEdge: .leading) {
            ScrollViewReader { list in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(choices, id: \.self) { choice in
                            Button {
                                model.set(property, to: choice)
                                isChoosing = false
                            } label: {
                                Text(ExposureLabel.text(for: choice, of: property))
                                    .fontWeight(choice == value ? .bold : .regular)
                                    .foregroundStyle(choice == value ? Color.accentColor : .primary)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(choice)
                        }
                    }
                }
                .onAppear { if let value { list.scrollTo(value, anchor: .center) } }
            }
            .frame(width: 140, height: 330)
        }
    }

    private func stepButton(_ symbol: String, _ offset: Int) -> some View {
        Button { model.step(property, by: offset) } label: {
            Image(systemName: symbol).frame(width: 44, height: 44)
        }
        .accessibilityLabel("\(offset > 0 ? "Next" : "Previous") \(name.title)")
    }
}

private struct LastPhoto: View {
    let url: URL
    let preview: CGImage?

    var body: some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let preview { Image(decorative: preview, scale: 1).resizable().scaledToFit() }
                Text(url.lastPathComponent).font(.caption)
            }
        }
        .buttonStyle(.plain)
        .help("Show in Finder")
    }
}

private struct TimingTable: View {
    let timings: Timings
    let copy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Timings (median)").font(.caption).foregroundStyle(.secondary)
            ForEach(Timings.Stage.allCases, id: \.self) { stage in
                HStack {
                    Text(stage.rawValue)
                    Spacer()
                    Text(timings.summary(stage).map { String(format: "%.0f \(stage.unit)", $0.median) } ?? "–")
                        .monospacedDigit()
                }
                .font(.caption)
            }
            Button("Copy report", action: copy).frame(minHeight: 32)
        }
    }
}
