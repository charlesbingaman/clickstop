import AppKit
import Combine
import Shoots
import Shortcuts
import SwiftUI
import Words

/// Settings > Shortcuts: every key of the app, found by name or by pressing part of it, and changed in place.
/// Laid out as the Mac's own keyboard shortcuts in System Settings.
struct ShortcutsPane: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @StateObject private var recorder: KeyRecorder

    private enum Page: Hashable { case keys(KeySection), marking, pointer }

    @ViewState private var page: Page? = .keys(.shooting)
    @ViewState private var openedAt: KeyPlace?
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
                SearchField(text: $search, prompt: loc("Search by name or key"))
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
                    ForEach(KeySection.allCases, id: \.self) { Label(loc(key: $0.rawValue), systemImage: $0.symbol).tag(Page.keys($0)) }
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
        .findsPressedKeys($search, settings.keys)
        .onAppear {
            recorder.undo = undoManager
            // What is on screen now is what someone most likely wants to change.
            let place = model.keyPlace
            if place != openedAt { (openedAt, page) = (place, .keys(place.sections[0])) }
        }
        .onChange(of: undoManager) { _, manager in recorder.undo = manager }
        .onChange(of: settings.keys) { recorder.forgetClash() }
        .onChange(of: settings.choices.markSets) { recorder.forgetClash() }
        .onDisappear(perform: recorder.stop)
        .confirmationDialog("Restore all shortcuts?", isPresented: $isResetting) {
            Button("Restore Defaults") { settings.changeKeys(loc("Restore Shortcuts"), undo: undoManager) { $0 = KeyMap() } }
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
                    Label(search.isEmpty ? loc("No Changed Shortcuts") : loc("Nothing Found"), systemImage: search.isEmpty ? "keyboard" : "magnifyingglass")
                } description: {
                    Text(search.isEmpty ? loc("Shortcuts that you change appear here.") : loc("No command is called \u{201C}\(search)\u{201D} or has that key."))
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
                        LabeledContent(loc(key: keys.title)) { HStack(spacing: 4) { ForEach(keys.shortcuts, id: \.self) { KeyCaps(shortcut: $0) } } }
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
        CommandRow(command: command, title: model.title(of: command, settings), keys: settings.keys, recorder: recorder) { name, change in
            settings.changeKeys(name, undo: undoManager, change)
        }
    }

    private func isFound(_ key: MarkingKey) -> Bool { KeySearch(search)?.finds(key.fullTitle, [Shortcut(KeyStroke(key.key))]) ?? true }

    private func isFound(_ command: KeyCommand) -> Bool {
        guard !showsOnlyChanged || settings.keys.isChanged(command) else { return false }
        return KeySearch(search)?.finds(model.title(of: command, settings), settings.keys.shortcuts(for: command)) ?? true
    }
}

extension ShootingModel {
    /// With the name of the camera's mode, or that of the setup.
    func title(of command: KeyCommand, _ settings: ScreenSettings) -> String {
        let place = KeyCommand.modes.firstIndex(of: command).flatMap { shootingModes.indices.contains($0) ? shootingModes[$0].name : nil }
            ?? KeyCommand.setups.firstIndex(of: command).flatMap { settings.setups.indices.contains($0) ? settings.setups[$0].name : nil }
        return place.map { "\(command.title): \($0)" } ?? command.title
    }

    /// Where the main window is now, which decides what a key does.
    var keyPlace: KeyPlace {
        if importer.isOpen { return importer.cull.isOpen ? .card : .importing }
        if library.isOpen { return library.isCulling ? .culling : .grid }
        return desk.current == nil ? .live : .photo
    }
}

/// Where the main window is, for a view beside it. Speaks only when that changes, and not with every frame of the live view.
@MainActor
private final class PlaceFollower: ObservableObject {
    @Published private(set) var place: KeyPlace
    private var following: AnyCancellable?

    init(_ model: ShootingModel) {
        place = model.keyPlace
        following = model.importer.objectWillChange.merge(with: model.importer.cull.objectWillChange, model.library.shown.objectWillChange)
            .merge(with: model.desk.$current.map { _ in })
            // They speak before the change.
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak model] in
                guard let self, let model, place != model.keyPlace else { return }
                place = model.keyPlace
            }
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
                    Button { change(loc("Restore Shortcut")) { $0.reset(command) } } label: { icon(loc("Restore Default"), "arrow.uturn.backward") }
                        .buttonStyle(.borderless)
                        .help(command.standard.isEmpty ? loc("Back to no shortcut") : loc("Back to \(command.standard.map(\.shortcut.title).joined(separator: ", "))"))
                }
                // Those that work only in some places have words behind them, and need a line each.
                let hasLimits = bindings.contains { KeyMap.limit(of: $0, for: command) != nil }
                let arrangement = hasLimits ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
                arrangement {
                    ForEach(bindings, id: \.self, content: chip)
                    if recorder.target == .command(command, old: nil) { KeyChip(shortcut: nil, isWaiting: true, first: recorder.first, action: recorder.stop) }
                }
                Button { recorder.begin(.command(command, old: nil)) } label: { icon(loc("Add Shortcut"), "plus") }
                    .buttonStyle(.borderless)
                    .help(bindings.isEmpty ? loc("Give it a shortcut") : loc("Add another shortcut"))
                    .accessibilityLabel(loc("Add a shortcut for \(title)"))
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
                    Button("Remove", systemImage: "minus.circle") { change(loc("Remove Shortcut")) { $0.remove(binding.shortcut, from: command) } }
                    if keys.isChanged(command) { Button("Restore Default", systemImage: "arrow.uturn.backward") { change(loc("Restore Shortcut")) { $0.reset(command) } } }
                }
                .accessibilityAction(named: "Remove") { change(loc("Remove Shortcut")) { $0.remove(binding.shortcut, from: command) } }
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
                    Text(first.map { loc("\($0.title) then…") } ?? loc("Press the keys")).font(Theme.text(12)).foregroundStyle(.tint)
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
        .help(isWaiting ? loc("Esc leaves it as it was") : loc("Click to change it. Control-click to remove it."))
        .accessibilityLabel(isWaiting ? loc("Press the keys") : shortcut?.words ?? "")
        .accessibilityHint(isWaiting ? "" : loc("Changes the shortcut"))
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
        [MarkingKey(target: .marking(index), key: set.key, title: loc("Show its zones on the photo"), fullTitle: loc("Mark with \(set.name)"))]
            + set.buttons.enumerated().map { zone, button in
                MarkingKey(target: .zone(zone, of: index), key: button.key, title: loc("Zone \(zone + 1): \(button.title())"), fullTitle: loc("\(set.name), zone \(zone + 1): \(button.title())"))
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
        (loc("Change a dial"), loc("Scroll over it or drag it")),
        (loc("Type a value"), loc("Double-click the dial")),
        (loc("Focus on a spot"), loc("Click the live view")),
        (loc("Zoom into the live view"), loc("Pinch, then drag to look around")),
        (loc("Take a burst"), loc("Hold the shutter button")),
        (loc("Open a photo"), loc("Click it in the filmstrip")),
        (loc("Compare photos"), loc("Command-click them in the filmstrip")),
        (loc("Zoom into a photo"), loc("Click it, or pinch")),
        (loc("Next or previous photo"), loc("Swipe sideways on the photo")),
        (loc("Rotate one of your lines"), loc("Scroll over the live view")),
        (loc("Change a marking button"), loc("Control-click it")),
        (loc("Resize a panel"), loc("Drag its edge, or double-click it to reset")),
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
                        ForEach(Controls.Reach.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
                    }
                }
                .disabled(!settings.controls.scrolls)
            } header: {
                Text("Scrolling")
            } footer: {
                Text("This is also for focus, your own lines, the picture overlay and the break between shoots. One notch of a mouse wheel is always one step.").formFooter()
            }
            Section {
                SliderRow(title: loc("Time for the second key"), value: Binding(get: { settings.controls.pause }, set: { settings.controls.pause = ($0 * 10).rounded() / 10 }),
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

/// Help > Keyboard Shortcuts: all keys as they are now, to look at while working. What works in the main window's view comes first.
struct ShortcutList: View {
    /// Not observed, because it changes with every frame of the live view.
    let model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @AppStorage("settingsPane", store: Storage.defaults) private var pane = "Layout"
    @Environment(\.openSettings) private var openSettings
    @StateObject private var follower: PlaceFollower
    @ViewState private var search = ""
    @ViewState private var isSearching = false

    init(model: ShootingModel, settings: ScreenSettings) {
        self.model = model
        self.settings = settings
        _follower = StateObject(wrappedValue: PlaceFollower(model))
    }

    var body: some View {
        let chapters = chapters
        VStack(spacing: 0) {
            if chapters.isEmpty {
                ContentUnavailableView("Nothing Found", systemImage: "magnifyingglass",
                                       description: Text(loc("No command is called \u{201C}\(search)\u{201D} or has that key. You can also press the keys in the search field.")))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    ForEach(chapters) { chapter in
                        ForEach(chapter.sections) { section in
                            Section {
                                ForEach(section.lines, id: \.self) { line in LabeledContent(line.title) { keys(line.parts) } }
                            } header: {
                                VStack(alignment: .leading, spacing: 12) {
                                    if section.id == chapter.sections.first?.id { title(of: chapter.nearness) }
                                    Text(section.title)
                                }
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                // From the top again in another view.
                .id(place)
            }
            Divider()
            HStack {
                Spacer()
                Button("Change Shortcuts…") { pane = "Shortcuts"; openSettings() }
            }
            .padding(12)
        }
        .frame(minWidth: 580, idealWidth: 600, maxWidth: 760, minHeight: 420, idealHeight: 700, maxHeight: .infinity)
        .searchable(text: $search, isPresented: $isSearching, placement: .toolbar, prompt: "Name or keys")
        .findsPressedKeys($search, settings.keys) { isSearching = true }
    }

    private var place: KeyPlace { follower.place }

    @ViewBuilder private func title(of nearness: KeyNearness) -> some View {
        let words = switch nearness {
        case .here: (title: loc("Now: \(place.title)"), detail: loc("These work in the main window now."))
        case .everywhere: (title: loc("In Every View"), detail: "")
        case .elsewhere: (title: loc("In Other Views"), detail: "")
        }
        VStack(alignment: .leading, spacing: 2) {
            Text(words.title).font(.title2.bold())
            if !words.detail.isEmpty { Text(words.detail).font(.callout).fontWeight(.regular).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: What is shown

    private struct Block: Identifiable {
        let id: String
        let title: String
        let lines: [KeyMap.Line]
    }

    private struct Chapter: Identifiable {
        let nearness: KeyNearness
        var sections: [Block]
        var id: KeyNearness { nearness }
    }

    private var chapters: [Chapter] {
        let search = KeySearch(search)
        let found = settings.keys.chapters(at: place, finding: search) { model.title(of: $0, settings) }
        return KeyNearness.allCases.compactMap { nearness in
            let groups = found.first { $0.nearness == nearness }?.sections.map { Block(id: "\(nearness) \($0.section)", title: loc(key: $0.section.rawValue), lines: $0.lines) } ?? []
            let marking = nearness == .everywhere ? [] : markingLines(search) { $0.keyPlaces.contains(place) == (nearness == .here) }
            let sections = groups + (marking.isEmpty ? [] : [Block(id: "\(nearness) marking", title: loc("Marking Buttons"), lines: marking)])
            return sections.isEmpty ? nil : Chapter(nearness: nearness, sections: sections)
        }
    }

    private func markingLines(_ search: KeySearch?, _ isWanted: (MarkSet) -> Bool) -> [KeyMap.Line] {
        settings.choices.markSets.enumerated().filter { isWanted($0.element) }.flatMap { index, set -> [KeyMap.Line] in
            guard let search else {
                return [KeyMap.Line(title: loc("Mark with \(set.name)"), parts: [.key(Shortcut(KeyStroke(set.key)))]),
                        KeyMap.Line(title: loc("Zones of \(set.name)"), parts: set.buttons.map { .key(Shortcut(KeyStroke($0.key))) })]
            }
            return MarkingKey.all(set, index).filter { search.finds($0.fullTitle, [Shortcut(KeyStroke($0.key))]) }
                .map { KeyMap.Line(title: $0.fullTitle, parts: [.key(Shortcut(KeyStroke($0.key)))]) }
        }
    }

    private func keys(_ parts: [KeyMap.Line.Part]) -> some View {
        HStack(spacing: 4) {
            if parts.isEmpty { Text("No shortcut").font(.callout).foregroundStyle(.secondary) }
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case .key(let shortcut): KeyCaps(shortcut: shortcut).foregroundStyle(Color.primary)
                case .word(let word): Text(word).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Lets someone press the keys they wonder about while the cursor is in a search field, instead of writing them out.
private struct PressedKeys: ViewModifier {
    @Binding var search: String
    let keys: KeyMap
    /// For Command-F. Nil leaves it to the menu bar.
    let find: (() -> Void)?
    @ViewState private var listener = Listener()

    func body(content: Content) -> some View {
        let text = $search
        listener.hear = { event, isTyping in
            if !isTyping, let find, KeyStroke(event) == KeyStroke("⌘F") {
                find()
                return true
            }
            // Keys alone and with Shift are text. The Mac's own, as Command-W and Command-V, are never used by a command.
            guard isTyping, !event.isPlain, let stroke = KeyStroke.readings(of: event).first(where: keys.isUsed) else { return false }
            text.wrappedValue = stroke.title
            return true
        }
        return content
            .background(WindowFinder { [listener] in listener.window = $0 })
            .onAppear(perform: listener.start)
            .onDisappear(perform: listener.stop)
    }

    @MainActor
    private final class Listener {
        weak var window: NSWindow?
        var hear: (NSEvent, _ isTyping: Bool) -> Bool = { _, _ in false }
        private var monitor: Any?

        func start() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, let window = self.window, event.window === window else { return false }
                    return self.hear(event, window.firstResponder is NSText)
                } ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

extension View {
    fileprivate func findsPressedKeys(_ search: Binding<String>, _ keys: KeyMap, find: (() -> Void)? = nil) -> some View {
        modifier(PressedKeys(search: search, keys: keys, find: find))
    }
}
