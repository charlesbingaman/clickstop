import Security
import SwiftUI
import Words

/// Who signed this copy of the app.
enum AppSignature {
    /// Whether macOS lets Shortcuts run its actions. It lists those of any app, but macOS 26 and 27 turn away an app without a
    /// developer's team in its signature ("requiresValidatedBundle" in the log of linkd).
    static let runsActions = team != nil

    private static let team: String? = {
        var code: SecCode?, file: SecStaticCode?, facts: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &facts) == errSecSuccess else { return nil }
        return (facts as? [CFString: Any])?[kSecCodeInfoTeamIdentifier] as? String
    }()
}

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
                        Text(loc("\u{201C}\(running.name)\u{201D} is running"))
                        if events.waiting > 0 { Text(events.waiting == 1 ? loc("1 more is waiting") : loc("\(events.waiting) more are waiting")).monospacedDigit() }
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
                    Text(AppSignature.runsActions ? loc("The actions are listed under Clickstop: take a photo, set the camera, start a set, find and mark photos.")
                         : loc("macOS lists the actions of this copy, but does not run them, because it is not signed with an Apple developer account. Use the action Run AppleScript with a script like this one, which takes a photo and passes it on."))
                }
                if !AppSignature.runsActions {
                    LabeledContent("Script for Run AppleScript") {
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Self.script, forType: .string)
                        }
                        .accessibilityLabel("Copy the script")
                    }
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
                    Button("Learn More\u{2026}") { help.show(.article("automation")) }.buttonStyle(.keyed(.link))
                }
            }
        }
        .formStyle(.grouped)
        .task { await events.look() }
    }

    static let script = """
        on run {input, parameters}
            tell application "Clickstop"
                set newPhoto to take photo
                return file of newPhoto
            end tell
        end run
        """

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
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                let name = events.chosen[event]?.name
                Button(name.map { $0.count > 36 ? $0.prefix(35) + "\u{2026}" : $0 } ?? loc("Choose\u{2026}")) { isChoosing = true }
                    .help(name ?? loc("Choose one of your shortcuts"))
                    .matchedPopover(isPresented: $isChoosing, arrowEdge: .bottom) {
                        AppleShortcutList(all: events.all, chosen: events.chosen[event]) {
                            events.choose($0, for: event)
                            isChoosing = false
                        }
                    }
                if events.chosen[event] != nil {
                    Button("Remove", systemImage: "xmark.circle.fill") { events.choose(nil, for: event) }
                        .labelStyle(.iconOnly).buttonStyle(.keyed(.plain)).foregroundStyle(.secondary)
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
                Text(all?.isEmpty == true ? loc("Make a shortcut in the Shortcuts app first.") : loc("No shortcut has this name."))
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
