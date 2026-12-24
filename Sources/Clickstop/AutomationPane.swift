import SwiftUI

/// Settings > Automation: what other apps can do with Clickstop, and which shortcuts it runs by itself.
struct AutomationPane: View {
    @ObservedObject var events: AutomationEvents
    let help: HelpDesk

    var body: some View {
        Form {
            Section {
                ForEach(AutomationEvents.Event.allCases, id: \.self) { EventRow(event: $0, events: events) }
                if let running = events.running {
                    LabeledContent {
                        Button("Stop", action: events.stop)
                    } label: {
                        Text("\u{201C}\(running.name)\u{201D} is running")
                        if events.waiting > 0 { Text(events.waiting == 1 ? "1 more is waiting" : "\(events.waiting) more are waiting").monospacedDigit() }
                    }
                }
                if let fault = events.fault { Label(fault, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
            } header: {
                Text("Run a Shortcut When")
            } footer: {
                Text("Shortcuts run one after the other beside Clickstop, so shooting never waits for them. What a shortcut does in Clickstop does not start another one.").formFooter()
            }
            Section {
                LabeledContent {
                    Button("Open Shortcuts") { open("com.apple.shortcuts") }
                } label: {
                    Text("Apple Shortcuts")
                    Text("The actions are listed under Clickstop: take a photo, set the camera, start a set, find and mark photos.")
                }
                LabeledContent {
                    Button("Open Dictionary") { open("com.apple.ScriptEditor2", with: Bundle.main.bundleURL) }
                } label: {
                    Text("AppleScript and JavaScript")
                    Text("Script Editor shows every word that Clickstop understands.")
                }
            } header: {
                Text("Control Clickstop from Other Apps")
            } footer: {
                HStack {
                    Spacer()
                    Button("Learn More\u{2026}") { help.show(.article("automation")) }.buttonStyle(.link)
                }
            }
        }
        .formStyle(.grouped)
        .task { await events.look() }
    }

    private func open(_ app: String, with file: URL? = nil) {
        guard let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        let choices = NSWorkspace.OpenConfiguration()
        if let file {
            NSWorkspace.shared.open([file], withApplicationAt: place, configuration: choices, completionHandler: nil)
        } else {
            NSWorkspace.shared.openApplication(at: place, configuration: choices, completionHandler: nil)
        }
    }
}

private struct EventRow: View {
    let event: AutomationEvents.Event
    @ObservedObject var events: AutomationEvents
    @ViewState private var isChoosing = false

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Button(events.chosen[event]?.name ?? "Choose\u{2026}") { isChoosing = true }
                    .lineLimit(1)
                    .frame(maxWidth: 260, alignment: .trailing)
                    .matchedPopover(isPresented: $isChoosing, arrowEdge: .bottom) {
                        AppleShortcutList(all: events.all, chosen: events.chosen[event]) {
                            events.choose($0, for: event)
                            isChoosing = false
                        }
                    }
                if events.chosen[event] != nil {
                    Button("Remove", systemImage: "xmark.circle.fill") { events.choose(nil, for: event) }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Run nothing when \(event.title.prefix(1).lowercased() + event.title.dropFirst())")
                }
            }
        } label: {
            Text(event.title)
            Text(event.input)
        }
    }
}

/// Someone can have hundreds, so they can be searched.
private struct AppleShortcutList: View {
    let all: [AutomationEvents.AppleShortcut]?
    let chosen: AutomationEvents.AppleShortcut?
    let choose: (AutomationEvents.AppleShortcut) -> Void
    @ViewState private var text = ""
    @ViewState private var marked: String?
    @FocusState private var isTyping: Bool

    private var found: [AutomationEvents.AppleShortcut] { (all ?? []).filter { text.isEmpty || $0.name.localizedStandardContains(text) } }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($isTyping)
                .padding(10)
                .onSubmit { if let one = found.first(where: { $0.id == marked }) ?? found.first { choose(one) } }
            Divider()
            if all == nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if found.isEmpty {
                Text(all?.isEmpty == true ? "Make a shortcut in the Shortcuts app first." : "No shortcut has this name.")
                    .foregroundStyle(.secondary).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(found, selection: $marked) { shortcut in
                    Text(shortcut.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        .onTapGesture { choose(shortcut) }
                }
                .onKeyPress(.return) {
                    guard let one = found.first(where: { $0.id == marked }) else { return .ignored }
                    choose(one)
                    return .handled
                }
            }
        }
        .frame(width: 320, height: 340)
        .onAppear {
            isTyping = true
            marked = chosen?.id
        }
    }
}
