import AppKit
import Manual
import Shortcuts
import SwiftUI
import Words

/// Names a command and waits for its key. While it runs, the keys do nothing else.
@MainActor
final class DrillKeys: ObservableObject {
    enum Reply: Equatable {
        case none, half
        /// What the pressed key does, if it does anything there.
        case wrong(KeyCommand?)
        case right
    }

    /// Nil while nothing is asked.
    @Published private(set) var drill: Drill?
    @Published private(set) var reply = Reply.none
    /// The keys of the answer that was right, to be seen for a moment.
    @Published private(set) var answered: KeyCommand?
    private(set) var commands: [KeyCommand] = []

    /// They belong to the Mac.
    private static let kept: Set<KeyStroke> = ["⌘Q", "⌘W", "⌘H", "⌘M", "⌘,"]
    private var monitor: Any?
    private var keys = KeyMap()
    private var going: Task<Void, Never>?
    var onEnd: (Drill, [KeyCommand]) -> Void = { _, _ in }

    func start(_ commands: [KeyCommand], _ keys: KeyMap, in window: NSWindow?) {
        stop()
        (self.commands, self.keys) = (commands, keys)
        (drill, reply, answered) = (Drill(commands, keys), .none, nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            let isUsed = MainActor.assumeIsolated { event.window === window && window?.attachedSheet == nil && self?.press(event) == true }
            return isUsed ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        going?.cancel()
        (monitor, going, drill, answered, reply) = (nil, nil, nil, nil, .none)
    }

    /// False for keys that keep their meaning: quitting, closing the window, and typing into the search field.
    private func press(_ event: NSEvent) -> Bool {
        guard drill?.command != nil, !(event.window?.firstResponder is NSText) else { return false }
        let strokes = KeyStroke.readings(of: event)
        if !Self.kept.isDisjoint(with: strokes) { return false }
        if strokes.first == KeyStroke("Esc") {
            stop()
            return true
        }
        // The next question comes in a moment.
        guard !event.isARepeat, answered == nil, let asked = drill?.command, !strokes.isEmpty else { return true }
        switch drill?.press(strokes, keys) {
        case .right?:
            (reply, answered) = (.right, asked)
            going = Task {
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled else { return }
                (reply, answered) = (.none, nil)
                if let drill, drill.command == nil { finish(drill) }
            }
        case .half?: reply = .half
        case .wrong(let other)?: reply = .wrong(other)
        case nil: break
        }
        return true
    }

    private func finish(_ drill: Drill) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        onEnd(drill, commands)
    }

    func reveal() {
        drill?.reveal()
        reply = .none
    }
}

struct DrillView: View {
    /// What is practiced.
    private enum Subject: Hashable {
        case use
        case section(KeySection)
    }

    @ObservedObject var help: HelpDesk
    @ObservedObject var settings: ScreenSettings
    @StateObject private var keys = DrillKeys()
    @ViewState private var subject = Subject.use
    @ViewState private var window: NSWindow?
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        VStack {
            if let drill = keys.drill {
                if keys.answered == nil, drill.command == nil { result(drill) } else { question(drill) }
            } else {
                choice
            }
        }
        .padding(40)
        // Without a smallest size the split view asks for one, gets that of the text one letter wide, and pushes the list out of the window.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(WindowFinder { found in
            // Not in the middle of drawing.
            DispatchQueue.main.async { window = found }
        })
        .onAppear { keys.onEnd = help.finish }
        .onDisappear(perform: keys.stop)
        .animation(isCalm ? nil : .easeOut(duration: 0.15), value: keys.reply)
    }

    // MARK: Choosing

    /// What was missed the last time comes first.
    private var commands: [KeyCommand] {
        let all: [KeyCommand] = switch subject {
        case .use: help.mainUse.keys
        case .section(let section): KeyCommand.allCases.filter { $0.sections.first == section }
        }
        let asked = all.filter { !settings.keys.shortcuts(for: $0).isEmpty }
        return asked.filter(help.missed.contains) + asked.filter { !help.missed.contains($0) }
    }

    private var choice: some View {
        VStack(spacing: 28) {
            PageHead(symbol: "keyboard", title: loc("Practice Shortcuts"),
                     text: loc("Clickstop names a command, and you press its key. Nothing happens to your photos or your camera, and what you miss comes again.")) { EmptyView() }
            Form {
                Picker("Practice", selection: $subject) {
                    Text(loc("Keys for \(help.mainUse.title)")).tag(Subject.use)
                    Divider()
                    ForEach(KeySection.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag(Subject.section($0)) }
                }
                Picker("You mostly shoot", selection: Binding(get: { help.mainUse }, set: { help.use = $0 })) {
                    ForEach(MainUse.allCases) { Text($0.title).tag($0) }
                }
            }
            .equallyWide()
            .fixedSize()
            Button(loc("Start with \(commands.count) Keys")) { start(commands) }
                .buttonStyle(.keyed(.borderedProminent)).controlSize(.large).keyboardShortcut(.defaultAction).disabled(commands.isEmpty)
        }
    }

    private func start(_ commands: [KeyCommand]) {
        window?.makeFirstResponder(nil)
        keys.start(commands, settings.keys, in: window)
    }

    // MARK: Asking

    private func question(_ drill: Drill) -> some View {
        let command = keys.answered ?? drill.command
        return VStack(spacing: 24) {
            ProgressView(value: Double(drill.done), total: Double(max(drill.count, 1))).frame(width: 260).accessibilityLabel("Learned")
            Spacer()
            if let command {
                VStack(spacing: 8) {
                    Text(Drill.place(of: command)).foregroundStyle(.secondary)
                    Text(command.title).font(.title.bold()).multilineTextAlignment(.center).frame(maxWidth: 520).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                answer(command, drill).frame(height: 72)
            }
            Spacer()
            HStack(spacing: 12) {
                Button("Stop", action: keys.stop)
                Button("Show Me the Key", action: keys.reveal).disabled(drill.isRevealed || keys.answered != nil)
            }
            .controlSize(.large)
        }
        .frame(maxHeight: 460)
    }

    @ViewBuilder private func answer(_ command: KeyCommand, _ drill: Drill) -> some View {
        let shortcuts = settings.keys.shortcuts(for: command)
        VStack(spacing: 10) {
            if keys.reply == .right || drill.isRevealed {
                HStack(spacing: 10) {
                    if keys.reply == .right { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Right") }
                    ForEach(Array(shortcuts.enumerated()), id: \.offset) { offset, shortcut in
                        if offset > 0 { Text("or").font(.callout).foregroundStyle(.secondary) }
                        LargeKeys(shortcut: shortcut)
                    }
                }
                .font(.title2)
            }
            switch keys.reply {
            case .half: Text("And now the second key").foregroundStyle(.secondary)
            case .wrong(let other):
                Label(other.map { loc("That is \u{201C}\($0.title)\u{201D}.") } ?? loc("Not this one. Try again."), systemImage: "xmark.circle").foregroundStyle(Theme.alert)
            case .none where !drill.isRevealed: Text("Press the key").foregroundStyle(.secondary)
            case .none: Text("Press it once now. It comes again in a moment.").foregroundStyle(.secondary)
            case .right: EmptyView()
            }
        }
    }

    // MARK: The end

    private func result(_ drill: Drill) -> some View {
        let isOne = drill.missed.count == 1
        return VStack(spacing: 24) {
            PageHead(symbol: drill.missed.isEmpty ? "checkmark.seal" : "keyboard", title: drill.missed.isEmpty ? loc("You Know Them All") : loc("\(drill.knownAtOnce) of \(drill.count) Right Away"),
                     text: drill.missed.isEmpty ? loc("Try another part of the app, or come back in a few days.")
                         : isOne ? loc("This one took a second look. It comes first the next time.") : loc("These took a second look. They come first the next time.")) { EmptyView() }
            if !drill.missed.isEmpty {
                ScrollView { KeyTable(commands: drill.missed) }.frame(maxWidth: ManualPage.width, maxHeight: CGFloat(min(drill.missed.count, 7)) * 35)
            }
            HStack(spacing: 12) {
                Button("Choose Others", action: keys.stop)
                if drill.missed.isEmpty {
                    Button("Again") { start(keys.commands) }.keyboardShortcut(.defaultAction)
                } else {
                    Button(isOne ? loc("Practice It Again") : loc("Practice These \(drill.missed.count) Again")) { start(drill.missed) }.buttonStyle(.keyed(.borderedProminent)).keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
        }
    }
}

/// Keys that can be read from a little farther away.
private struct LargeKeys: View {
    let shortcut: Shortcut

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(shortcut.strokes.enumerated()), id: \.offset) { index, stroke in
                if index > 0 { Text("then").font(.callout).foregroundStyle(.secondary) }
                Text(stroke.title)
                    .font(.system(size: 20, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(minWidth: 40, minHeight: 40)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(shortcut.words)
    }
}

private extension View {
    /// Menus below each other end at the same place, however long their words are.
    @ViewBuilder
    func equallyWide() -> some View {
        if #available(macOS 26.0, *) { buttonSizing(.flexible) } else { self }
    }
}
