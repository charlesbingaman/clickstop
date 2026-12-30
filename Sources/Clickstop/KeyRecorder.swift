import AppKit
import Shoots
import Shortcuts
import SwiftUI
import Words

/// Listens for the next keys, and makes a shortcut of them.
@MainActor
final class KeyRecorder: ObservableObject {
    /// What gets the keys.
    enum Target: Hashable {
        /// - Parameter old: the shortcut that is replaced. Nil for one more.
        case command(KeyCommand, old: Shortcut?)
        /// A marking button, by its place in the list.
        case marking(Int)
        case zone(Int, of: Int)
    }

    /// The keys that were pressed do something else already.
    struct Clash: Equatable {
        let target: Target
        let shortcut: Shortcut
        let words: String
        /// Whether they can be taken away from there.
        let canTake: Bool
    }

    /// What is waiting for its keys.
    @Published private(set) var target: Target?
    /// The first of two keys, while the second may still come.
    @Published private(set) var first: KeyStroke?
    @Published private(set) var clash: Clash?

    private let settings: ScreenSettings
    /// That of the window with the recorder.
    weak var undo: UndoManager?
    private var monitor: Any?
    private var leaving: NSObjectProtocol?
    private var waiting: Task<Void, Never>?

    init(settings: ScreenSettings) { self.settings = settings }

    func begin(_ target: Target) {
        stop()
        self.target = target
        // Out of the search field, where the next keys and Undo would go otherwise.
        NSApplication.shared.keyWindow?.makeFirstResponder(nil)
        // Before the menu bar, or Command-N would open a new shoot.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.hear(event) }
            return nil
        }
        // In another window the keys mean what they always do.
        leaving = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let leaving { NotificationCenter.default.removeObserver(leaving) }
        waiting?.cancel()
        (monitor, leaving, waiting) = (nil, nil, nil)
        (target, first, clash) = (nil, nil, nil)
    }

    private func hear(_ event: NSEvent) {
        guard !event.isARepeat, let target else { return }
        guard let stroke = KeyStroke.typed(event, settings.keys) else { return NSSound.beep() }
        if stroke == KeyStroke("Esc") { return stop() }
        waiting?.cancel()
        switch target {
        case .marking, .zone:
            // Their keys are named on small buttons, and are for a finger that stays where it is.
            guard stroke.modifiers.isEmpty, stroke.key.count == 1 else { return NSSound.beep() }
            finish(Shortcut(stroke), for: target)
        case .command:
            if let first { return finish(Shortcut(first, stroke), for: target) }
            // Only keys that are pressed alone may begin a shortcut of two.
            guard stroke.modifiers.subtracting(.shift).isEmpty else { return finish(Shortcut(stroke), for: target) }
            first = stroke
            waiting = Task {
                try? await Task.sleep(for: .seconds(settings.controls.pause))
                if !Task.isCancelled { finish(Shortcut(stroke), for: target) }
            }
        }
    }

    private func finish(_ shortcut: Shortcut, for target: Target) {
        stop()
        let clash = clash(of: shortcut, for: target)
        if let clash { self.clash = clash } else { give(shortcut, to: target) }
    }

    /// After any change, Undo too: the question was about keys that may belong to something else now.
    func forgetClash() { clash = nil }

    /// Takes the keys away from what has them.
    func take(_ clash: Clash) {
        self.clash = nil
        guard clash.canTake else { return }
        give(clash.shortcut, to: clash.target)
    }

    // MARK: What the keys do already

    private func clash(of shortcut: Shortcut, for target: Target) -> Clash? {
        let sets = settings.choices.markSets
        var words: [String] = [], canTake = true
        func add(_ conflicts: [KeyMap.Conflict]) {
            words += conflicts.map { Self.words(for: $0, shortcut) }
            canTake = canTake && conflicts.allSatisfy(\.canGiveWay)
        }
        switch target {
        case .command(let command, _):
            if settings.keys.shortcuts(for: command).contains(shortcut) { return nil }
            add(settings.keys.conflicts(of: shortcut, for: command, marking: settings.markingKeys()))
        case .marking(let index):
            guard sets.indices.contains(index), let key = shortcut.single?.key else { return nil }
            add(settings.keys.conflicts(of: shortcut, for: nil, in: sets[index].keyPlaces))
            add(settings.markingKeys(except: index).filter { $0.key == key }.map { .marking(name: $0.name) })
        case .zone(let zone, let index):
            guard sets.indices.contains(index), let key = shortcut.single?.key else { return nil }
            if let other = sets[index].buttons.indices.first(where: { $0 != zone && sets[index].buttons[$0].key == key }) {
                (words, canTake) = ([loc("\(key) is the key of zone \(other + 1) already.")], false)
            }
        }
        return words.isEmpty ? nil : Clash(target: target, shortcut: shortcut, words: words.prefix(3).joined(separator: " "), canTake: canTake)
    }

    static func words(for conflict: KeyMap.Conflict, _ shortcut: Shortcut) -> String {
        switch conflict {
        case .command(let other, let theirs) where theirs == shortcut: loc("\(shortcut.title) is used for \u{201C}\(other.title)\u{201D}.")
        case .command(let other, let theirs) where theirs.strokes.count < shortcut.strokes.count:
            loc("\(theirs.title) alone is used for \u{201C}\(other.title)\u{201D}, and does not wait for a second key.")
        case .command(let other, let theirs): loc("\(shortcut.title) begins \(theirs.title), which is used for \u{201C}\(other.title)\u{201D}.")
        case .marking(let name): loc("\(shortcut.title) is the key of the marking button \(name).")
        case .fixed(let fixed): loc("\(shortcut.title) is always used for \u{201C}\(fixed.title)\u{201D}.")
        case .system: loc("The Mac uses \(shortcut.title) itself.")
        }
    }

    // MARK: Changing

    private func give(_ shortcut: Shortcut, to target: Target) {
        switch target {
        case .command(let command, let old):
            settings.changeKeys(loc("Change Shortcut"), undo: undo) { $0.give(shortcut, to: command, insteadOf: old) }
        case .marking(let index):
            guard let key = shortcut.single?.key, settings.choices.markSets.indices.contains(index) else { return }
            var keys = settings.keys
            for case .command(let other, let theirs) in keys.conflicts(of: shortcut, for: nil, in: settings.choices.markSets[index].keyPlaces) { keys.remove(theirs, from: other) }
            settings.changeMarkingKey(of: index, zone: nil, to: key, keys, undo: undo)
        case .zone(let zone, let index):
            if let key = shortcut.single?.key { settings.changeMarkingKey(of: index, zone: zone, to: key, settings.keys, undo: undo) }
        }
    }
}
