import AppKit
import Shoots
import Shortcuts
import SwiftUI

/// Settings > Shortcuts: every key of the app, found by name or by pressing part of it, and changed in place.
/// Laid out as the Mac's own keyboard shortcuts in System Settings.
struct ShortcutsPane: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @StateObject private var recorder: KeyRecorder

    private enum Page: Hashable { case keys(KeySection), marking, pointer }

    @ViewState private var page: Page? = .keys(.shooting)
    @ViewState private var search = ""
    @ViewState private var showsOnlyChanged = false
    @ViewState private var isResetting = false
    @Environment(\.undoManager) private var undoManager

    init(model: ShootingModel, settings: ScreenSettings) {
        self.model = model
        self.settings = settings
        _recorder = StateObject(wrappedValue: KeyRecorder(settings: settings))
    }

    /// Whether the sections make room for what was found in all of them.
    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty || showsOnlyChanged }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SearchField(text: $search, prompt: "Search by name or key")
                Picker("Show", selection: $showsOnlyChanged) {
                    Text("All").tag(false)
                    Text("Changed").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            HStack(spacing: 0) {
                List(selection: Binding(get: { isSearching ? nil : page }, set: { new in
                    guard let new else { return }
                    (page, search, showsOnlyChanged) = (new, "", false)
                    recorder.stop()
                })) {
                    ForEach(KeySection.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.symbol).tag(Page.keys($0)) }
                    Label("Marking Buttons", systemImage: "square.grid.2x2").tag(Page.marking)
                    Label("Mouse and Trackpad", systemImage: "computermouse").tag(Page.pointer)
                }
                .listStyle(.sidebar)
                .frame(width: 208)
                Divider()
                rows
            }
            Divider()
            HStack {
                Text("Click a shortcut to change it, then press the new keys. Two keys one after the other work too.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Restore Defaults…") { isResetting = true }.disabled(settings.keys == KeyMap())
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(height: 580)
        .onAppear { recorder.undo = undoManager }
        .onChange(of: undoManager) { _, manager in recorder.undo = manager }
        .onChange(of: settings.keys) { recorder.forgetClash() }
        .onChange(of: settings.choices.markSets) { recorder.forgetClash() }
        .onDisappear(perform: recorder.stop)
        .confirmationDialog("Restore all shortcuts?", isPresented: $isResetting) {
            Button("Restore Defaults") { settings.changeKeys("Restore Shortcuts", undo: undoManager) { $0 = KeyMap() } }
        } message: {
            Text("Every command gets back the keys that Clickstop came with. The keys of your marking buttons stay.")
        }
    }

    // MARK: What is shown

    @ViewBuilder private var rows: some View {
        if isSearching {
            let found = KeySection.allCases.map { section in (section, KeyCommand.allCases.filter { $0.sections.first == section && isFound($0) }) }.filter { !$0.1.isEmpty }
            let marking = showsOnlyChanged ? [] : MarkingKey.all(settings).filter(isFound)
            if found.isEmpty, marking.isEmpty {
                ContentUnavailableView {
                    Label(search.isEmpty ? "No Changed Shortcuts" : "Nothing Found", systemImage: search.isEmpty ? "keyboard" : "magnifyingglass")
                } description: {
                    Text(search.isEmpty ? "Shortcuts that you change appear here." : "No command is called \u{201C}\(search)\u{201D} or has that key.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    ForEach(found, id: \.0) { section, commands in Section(section.rawValue) { ForEach(commands, id: \.self, content: row) } }
                    if !marking.isEmpty { Section("Marking Buttons") { ForEach(marking, id: \.target) { MarkingKeyRow(key: $0, title: $0.fullTitle, recorder: recorder) } } }
                }
                .formStyle(.grouped)
            }
        } else {
            switch page {
            case .marking: MarkingKeyRows(settings: settings, recorder: recorder)
            case .pointer: PointerRows(settings: settings)
            case .keys(let section): form(for: section).id(section)
            case nil: form(for: .shooting)
            }
        }
    }

    private func form(for section: KeySection) -> some View {
        let fixed = FixedKeys.all.filter { $0.section == section }
        return Form {
            Section { ForEach(KeyCommand.allCases.filter { $0.sections.contains(section) }, id: \.self, content: row) }
            if !fixed.isEmpty {
                Section {
                    ForEach(fixed, id: \.self) { keys in
                        LabeledContent(keys.title) { HStack(spacing: 4) { ForEach(keys.shortcuts, id: \.self) { KeyCaps(shortcut: $0) } } }
                    }
                } header: {
                    Text("Always the Same")
                } footer: {
                    Text("These belong to what is on the screen, or to every app on the Mac.").formFooter()
                }
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ command: KeyCommand) -> some View {
        CommandRow(command: command, title: title(of: command), keys: settings.keys, recorder: recorder) { name, change in
            settings.changeKeys(name, undo: undoManager, change)
        }
    }

    /// With the name of the camera's mode, or that of the setup.
    private func title(of command: KeyCommand) -> String {
        let place = KeyCommand.modes.firstIndex(of: command).flatMap { model.shootingModes.indices.contains($0) ? model.shootingModes[$0].name : nil }
            ?? KeyCommand.setups.firstIndex(of: command).flatMap { settings.setups.indices.contains($0) ? settings.setups[$0].name : nil }
        return place.map { "\(command.title): \($0)" } ?? command.title
    }

    private func isFound(_ key: MarkingKey) -> Bool {
        let words = search.trimmingCharacters(in: .whitespaces)
        return words.count == 1 ? key.key.localizedCaseInsensitiveContains(words) : key.fullTitle.localizedCaseInsensitiveContains(words)
    }

    private func isFound(_ command: KeyCommand) -> Bool {
        guard !showsOnlyChanged || settings.keys.isChanged(command) else { return false }
        let words = search.trimmingCharacters(in: .whitespaces)
        if words.isEmpty { return true }
        let shortcuts = settings.keys.shortcuts(for: command)
        // One character is a key. In the names it would be nearly everywhere.
        if words.count == 1 { return shortcuts.contains { $0.strokes.contains { $0.title.localizedCaseInsensitiveContains(words) && ($0.key.count == 1 || $0.title == words || "⌃⌥⇧⌘".contains(words)) } } }
        return title(of: command).localizedCaseInsensitiveContains(words)
            || shortcuts.contains { $0.title.localizedCaseInsensitiveContains(words) || $0.words.localizedCaseInsensitiveContains(words) }
    }
}

// MARK: Rows

/// A command with its shortcuts. Each can be clicked and typed anew.
private struct CommandRow: View {
    let command: KeyCommand
    let title: String
    let keys: KeyMap
    @ObservedObject var recorder: KeyRecorder
    let change: (_ name: String, (inout KeyMap) -> Void) -> Void

    var body: some View {
        let bindings = keys.bindings(of: command), isChanged = keys.isChanged(command)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(title).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if isChanged {
                    Button { change("Restore Shortcut") { $0.reset(command) } } label: { icon("Restore Default", "arrow.uturn.backward") }
                        .buttonStyle(.borderless)
                        .help(command.standard.isEmpty ? "Back to no shortcut" : "Back to \(command.standard.map(\.shortcut.title).joined(separator: ", "))")
                }
                // Those that work only in some places have words behind them, and need a line each.
                let hasLimits = bindings.contains { KeyMap.limit(of: $0, for: command) != nil }
                let arrangement = hasLimits ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
                arrangement {
                    ForEach(bindings, id: \.self, content: chip)
                    if recorder.target == .command(command, old: nil) { KeyChip(shortcut: nil, isWaiting: true, first: recorder.first, action: recorder.stop) }
                }
                Button { recorder.begin(.command(command, old: nil)) } label: { icon("Add Shortcut", "plus") }
                    .buttonStyle(.borderless)
                    .help(bindings.isEmpty ? "Give it a shortcut" : "Add another shortcut")
                    .accessibilityLabel("Add a shortcut for \(title)")
            }
            .frame(minHeight: KeyChip.height)
            if let clash = recorder.clash, case .command(command, _) = clash.target { ClashLine(clash: clash, recorder: recorder) }
        }
    }

    /// Large enough for a finger.
    private func icon(_ name: String, _ symbol: String) -> some View {
        Label(name, systemImage: symbol).labelStyle(.iconOnly).frame(width: 24, height: KeyChip.height).contentShape(Rectangle())
    }

    private func chip(_ binding: KeyBinding) -> some View {
        let target = KeyRecorder.Target.command(command, old: binding.shortcut), isWaiting = recorder.target == target
        return HStack(spacing: 6) {
            KeyChip(shortcut: binding.shortcut, isWaiting: isWaiting, first: recorder.first) { isWaiting ? recorder.stop() : recorder.begin(target) }
                .contextMenu {
                    Button("Change…", systemImage: "keyboard") { recorder.begin(target) }
                    Button("Remove", systemImage: "minus.circle") { change("Remove Shortcut") { $0.remove(binding.shortcut, from: command) } }
                    if keys.isChanged(command) { Button("Restore Default", systemImage: "arrow.uturn.backward") { change("Restore Shortcut") { $0.reset(command) } } }
                }
                .accessibilityAction(named: "Remove") { change("Remove Shortcut") { $0.remove(binding.shortcut, from: command) } }
            if let limit = KeyMap.limit(of: binding, for: command) { Text(limit).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

/// A shortcut that can be clicked to type another one.
private struct KeyChip: View {
    let shortcut: Shortcut?
    let isWaiting: Bool
    let first: KeyStroke?
    let action: () -> Void

    static let height: CGFloat = 26
    @ViewState private var isPointedAt = false

    var body: some View {
        Button(action: action) {
            Group {
                if isWaiting {
                    Text(first.map { "\($0.title) then…" } ?? "Press the keys").font(Theme.text(12)).foregroundStyle(.tint)
                } else if let shortcut {
                    KeyCaps(shortcut: shortcut)
                }
            }
            .padding(.horizontal, 5)
            .frame(minHeight: Self.height)
            // Beside a label, a form would dim it, and it would look as if it could not be clicked.
            .foregroundStyle(Color.primary)
            .background(isPointedAt && !isWaiting ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Theme.control))
            .overlay { if isWaiting { RoundedRectangle(cornerRadius: Theme.control).strokeBorder(.tint, lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isPointedAt = $0 }
        .help(isWaiting ? "Esc leaves it as it was" : "Click to change it. Control-click to remove it.")
        .accessibilityLabel(isWaiting ? "Press the keys" : shortcut?.words ?? "")
        .accessibilityHint(isWaiting ? "" : "Changes the shortcut")
    }
}

/// What the keys do already, and the choice to have them here.
private struct ClashLine: View {
    let clash: KeyRecorder.Clash
    let recorder: KeyRecorder

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Label(clash.words, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button("Cancel", action: recorder.stop).keyboardShortcut(.cancelAction)
            if clash.canTake {
                Button("Use It Here") { recorder.take(clash) }
            } else {
                Button("Try Another") { recorder.begin(clash.target) }
            }
        }
        .font(.callout)
        .controlSize(.small)
    }
}

/// The key of a marking button or of one of its zones.
private struct MarkingKey {
    let target: KeyRecorder.Target
    let key: String
    let title: String
    /// Where the button is not named above it.
    let fullTitle: String

    @MainActor static func all(_ settings: ScreenSettings) -> [MarkingKey] { settings.choices.markSets.indices.flatMap { all(settings.choices.markSets[$0], $0) } }

    static func all(_ set: MarkSet, _ index: Int) -> [MarkingKey] {
        [MarkingKey(target: .marking(index), key: set.key, title: "Show its zones on the photo", fullTitle: "Mark with \(set.name)")]
            + set.buttons.enumerated().map { zone, button in
                MarkingKey(target: .zone(zone, of: index), key: button.key, title: "Zone \(zone + 1): \(button.title())", fullTitle: "\(set.name), zone \(zone + 1): \(button.title())")
            }
    }
}

/// The keys of the marking buttons and of their zones, which are set up with the buttons and can be changed here too.
private struct MarkingKeyRows: View {
    @ObservedObject var settings: ScreenSettings
    @ObservedObject var recorder: KeyRecorder

    var body: some View {
        Form {
            ForEach(Array(settings.choices.markSets.enumerated()), id: \.offset) { index, set in
                Section(set.name) { ForEach(MarkingKey.all(set, index), id: \.target) { MarkingKeyRow(key: $0, title: $0.title, recorder: recorder) } }
            }
            Section {
            } footer: {
                Text("While its zones are on a photo, their keys go before everything else. What the zones do is under Marking.").formFooter()
            }
        }
        .formStyle(.grouped)
    }
}

private struct MarkingKeyRow: View {
    let key: MarkingKey
    let title: String
    @ObservedObject var recorder: KeyRecorder

    var body: some View {
        let isWaiting = recorder.target == key.target
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(title) {
                KeyChip(shortcut: Shortcut(KeyStroke(key.key)), isWaiting: isWaiting, first: nil) { isWaiting ? recorder.stop() : recorder.begin(key.target) }
            }
            .frame(minHeight: KeyChip.height + 4)
            if let clash = recorder.clash, clash.target == key.target { ClashLine(clash: clash, recorder: recorder) }
        }
    }
}

/// What the mouse, the trackpad and a finger do, and how fast.
private struct PointerRows: View {
    @ObservedObject var settings: ScreenSettings

    private static let gestures: [(what: String, how: String)] = [
        ("Change a dial", "Scroll over it or drag it"),
        ("Type a value", "Double-click the dial"),
        ("Focus on a spot", "Click the live view"),
        ("Zoom into the live view", "Pinch, then drag to look around"),
        ("Take a burst", "Hold the shutter button"),
        ("Open a photo", "Click it in the filmstrip"),
        ("Compare photos", "Command-click them in the filmstrip"),
        ("Zoom into a photo", "Click it, or pinch"),
        ("Next or previous photo", "Swipe sideways on the photo"),
        ("Rotate one of your lines", "Scroll over the live view"),
        ("Change a marking button", "Control-click it"),
        ("Resize a panel", "Drag its edge, or double-click it to reset"),
    ]

    var body: some View {
        Form {
            Section {
                Toggle("Scroll over a dial to change it", isOn: $settings.controls.scrolls)
                Group {
                    Picker("Scroll up to", selection: $settings.controls.isReversed) {
                        Text("Raise the value").tag(false)
                        Text("Lower the value").tag(true)
                    }
                    Picker("Trackpad travel for one step", selection: $settings.controls.reach) {
                        ForEach(Controls.Reach.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                }
                .disabled(!settings.controls.scrolls)
            } header: {
                Text("Scrolling")
            } footer: {
                Text("This is also for focus, your own lines, the picture overlay and the break between shoots. One notch of a mouse wheel is always one step.").formFooter()
            }
            Section {
                SliderRow(title: "Time for the second key", value: Binding(get: { settings.controls.pause }, set: { settings.controls.pause = ($0 * 10).rounded() / 10 }),
                          range: Controls.pauses, text: String(format: "%.1f s", settings.controls.pause))
            } header: {
                Text("Shortcuts of Two Keys")
            } footer: {
                Text("If the second key comes later, the two count as single keys.").formFooter()
            }
            Section("Without the Keyboard") { ForEach(Self.gestures, id: \.what) { LabeledContent($0.what, value: $0.how) } }
        }
        .formStyle(.grouped)
    }
}

/// The Mac's own search field. SwiftUI has it only in toolbars, and the one of the Settings window has the tabs.
private struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = prompt
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func controlTextDidChange(_ notification: Notification) { if let field = notification.object as? NSSearchField { text.wrappedValue = field.stringValue } }
    }
}

// MARK: Help

/// Help > Keyboard Shortcuts: all keys as they are now, to look at while working.
struct ShortcutList: View {
    @ObservedObject var settings: ScreenSettings
    @AppStorage("settingsPane", store: Storage.defaults) private var pane = "Layout"
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            Form {
                ForEach(KeySection.allCases, id: \.self) { section in
                    Section(section.rawValue) { ForEach(settings.keys.lines(in: section), id: \.self) { line in LabeledContent(line.title) { keys(line.parts) } } }
                }
                Section("Marking Buttons") {
                    ForEach(Array(settings.choices.markSets.enumerated()), id: \.offset) { _, set in
                        LabeledContent("Mark with \(set.name)") { keys([.key(Shortcut(KeyStroke(set.key)))]) }
                        LabeledContent("Its zones") { keys(set.buttons.map { .key(Shortcut(KeyStroke($0.key))) }) }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Change Shortcuts…") { pane = "Shortcuts"; openSettings() }
            }
            .padding(12)
        }
        .frame(width: 480, height: 660)
    }

    private func keys(_ parts: [KeyMap.Line.Part]) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case .key(let shortcut): KeyCaps(shortcut: shortcut).foregroundStyle(Color.primary)
                case .word(let word): Text(word).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }
}
