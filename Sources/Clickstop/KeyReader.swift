import AppKit
import Shoots
import Shortcuts
import SwiftUI
import Words

extension KeyStroke {
    private static let names: [UInt16: String] = [
        36: "Return", 76: "Return", 48: "Tab", 49: "Space", 51: "Delete", 117: "Delete", 53: "Esc", 123: "Left", 124: "Right", 125: "Down", 126: "Up",
        115: "Home", 119: "End", 116: "PageUp", 121: "PageDown",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19",
    ]
    /// The row above the letters. Counted from the key's place, because some keyboards need Shift for a digit.
    private static let digits: [UInt16: String] = [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0"]
    /// Signs that some keyboards do not have, by where they are on a US keyboard.
    private static let places: [UInt16: String] = [42: "\\", 43: ",", 47: ".", 44: "/"]

    /// The key as it is called in Settings. Nil for a press that is none, as Shift alone or a dead key.
    init?(_ event: NSEvent) {
        guard event.type == .keyDown || event.type == .keyUp else { return nil }
        let held = event.modifierFlags
        var modifiers = Modifiers()
        if held.contains(.control) { modifiers.insert(.control) }
        if held.contains(.option) { modifiers.insert(.option) }
        if held.contains(.shift) { modifiers.insert(.shift) }
        if held.contains(.command) { modifiers.insert(.command) }
        if let name = Self.names[event.keyCode] ?? Self.digits[event.keyCode] {
            self.init(name, modifiers)
        } else if let sign = event.characters(byApplyingModifiers: [])?.uppercased(), sign.count == 1, sign.unicodeScalars.allSatisfy({ $0.value > 32 && !(0xF700...0xF8FF).contains($0.value) }) {
            self.init(sign, modifiers)
        } else {
            return nil
        }
    }

    /// All that a press can mean, the most exact first: the key with what is held, the sign that Shift makes of it,
    /// the key without Shift, and the key that is in this place on a US keyboard.
    static func readings(of event: NSEvent) -> [KeyStroke] {
        guard let stroke = KeyStroke(event) else { return [] }
        var all = [stroke]
        if stroke.modifiers == .shift {
            if names[event.keyCode] == nil, let sign = event.charactersIgnoringModifiers, sign.count == 1, sign.uppercased() != stroke.key { all.append(KeyStroke(sign)) }
            all.append(stroke.withoutShift)
        }
        if let sign = places[event.keyCode], sign != stroke.key { all.append(KeyStroke(sign, stroke.modifiers)) }
        return all
    }
}

extension KeyStroke {
    /// What someone typed to make a shortcut of it. "?" stays "?" where the app has a command for it, and is not Shift with another key.
    static func typed(_ event: NSEvent, _ keys: KeyMap) -> KeyStroke? {
        guard let stroke = KeyStroke(event) else { return nil }
        return readings(of: event).first { $0 != stroke && $0 != stroke.withoutShift && $0.modifiers.isEmpty && stroke.modifiers == .shift && keys.isUsed($0) } ?? stroke
    }
}

extension NSEvent {
    /// Without Command, Option or Control. Shift is allowed.
    var isPlain: Bool { modifierFlags.isDisjoint(with: [.command, .option, .control]) }
    /// The name of a key that always does the same on a screen, as the arrows. Nil if something is held with it.
    var plainKey: String? { isPlain ? KeyStroke(self)?.key : nil }
}

/// Tells what a key means on a screen: one of the zones on a photo, a marking button, or a command of one or two keys.
@MainActor
final class KeyReader {
    enum Reading {
        /// A zone or a marking button has used it.
        case used
        case command(KeyCommand)
        case nothing
    }

    /// So long a marking button waits in the live view for a second key, before the newest photo takes the live view's place.
    private static let patience = 0.3

    private let marking = MarkKeys()
    private var first: (stroke: KeyStroke, time: TimeInterval, place: KeyPlace)?
    /// A marking button that has not opened the newest photo yet.
    private var late: (press: () -> Void, key: UInt16, isWhileHeld: Bool, task: Task<Void, Never>)?

    /// - Parameter desk: where the marking buttons mark. Nil where there are none.
    func read(_ event: NSEvent, in place: KeyPlace, _ desk: PhotoDesk?, _ settings: ScreenSettings) -> Reading {
        let strokes = KeyStroke.readings(of: event), keys = settings.keys, before = first
        var place = place
        guard let stroke = strokes.first else { return .nothing }
        // With Full Keyboard Access, Tab goes from one control to the next.
        if stroke.withoutShift == KeyStroke("Tab"), NSApplication.shared.isFullKeyboardAccessEnabled { return .nothing }
        if place != .live, desk?.pressForCrop(event) == true {
            first = nil
            return .used
        }
        /// Most commands happen once, however long the key is held down.
        func reading(_ command: KeyCommand) -> Reading { event.isARepeat && !command.repeats ? .used : .command(command) }
        // A key that is held down is not pressed twice.
        if !event.isARepeat { first = nil }
        var ending: KeyCommand?
        if !event.isARepeat, let before, event.timestamp - before.time < settings.controls.pause { ending = keys.command(after: before.stroke, for: strokes, in: before.place) }
        if let late {
            self.late = nil
            late.task.cancel()
            if ending == nil {
                late.press()
                if desk?.current != nil { place = .photo }
            }
        }
        // Someone chose this one with Shift, so it goes before a marking button on the same key.
        if stroke.modifiers == .shift, let command = keys.command(for: [stroke], in: place) { return reading(command) }
        if let desk, event.isPlain, place != .live {
            // Zones have the digits while they are up, and one without a zone does nothing.
            if marking.pressZone(event, desk, settings.choices) || (desk.markSet != nil && MarkKeys.digit(event) != nil) { return .used }
        }
        var isBeginning = false
        if !event.isARepeat {
            if let before, let ending {
                // The first key may have been that of a marking button, which has answered already.
                if let desk { marking.takeBack(from: before.time, on: desk) }
                return .command(ending)
            }
            if let start = strokes.first(where: { keys.begins(with: $0, in: place) }) { (first, isBeginning) = ((start, event.timestamp, place), true) }
        }
        if let desk, event.isPlain {
            let choices = settings.choices, isShooting = [.live, .photo].contains(place)
            if isBeginning, place == .live, let set = MarkKeys.set(for: event, choices, .shooting) {
                let press = { [marking] in _ = marking.pressSwitch(event, desk, choices, .shooting) }
                late = (press, event.keyCode, set.look.showing == .held, Task { [weak self] in
                    try? await Task.sleep(for: .seconds(Self.patience))
                    guard !Task.isCancelled else { return }
                    self?.late = nil
                    press()
                })
                return .used
            }
            if marking.pressSwitch(event, desk, choices, isShooting ? .shooting : .culling) { return .used }
        }
        if let command = keys.command(for: strokes, in: place) { return reading(command) }
        // Without a sound while the second key may still come.
        return isBeginning ? .used : .nothing
    }

    func release(_ event: NSEvent, _ desk: PhotoDesk) -> Bool {
        if let late, late.isWhileHeld, late.key == event.keyCode {
            // Its zones show only while the key is down, and it was let go before they came.
            late.task.cancel()
            self.late = nil
            return true
        }
        return marking.release(event, desk)
    }
}

// MARK: On screen

private struct KeyMapKey: EnvironmentKey {
    static let defaultValue = KeyMap()
}

extension EnvironmentValues {
    /// The shortcuts as they are now, for the tips on buttons.
    var keys: KeyMap {
        get { self[KeyMapKey.self] }
        set { self[KeyMapKey.self] = newValue }
    }
}

extension KeyStroke {
    /// For an item in the menu bar.
    /// - Parameter isChosen: someone has typed it on this keyboard, so it must not be moved to another key, as the Mac does for other languages.
    func menuShortcut(isChosen: Bool) -> KeyboardShortcut? {
        let named: [String: KeyEquivalent] = ["Space": .space, "Return": .return, "Tab": .tab, "Esc": .escape, "Delete": .delete, "Left": .leftArrow, "Right": .rightArrow,
                                              "Up": .upArrow, "Down": .downArrow, "Home": .home, "End": .end, "PageUp": .pageUp, "PageDown": .pageDown]
        var held = EventModifiers()
        if modifiers.contains(.control) { held.insert(.control) }
        if modifiers.contains(.option) { held.insert(.option) }
        if modifiers.contains(.shift) { held.insert(.shift) }
        if modifiers.contains(.command) { held.insert(.command) }
        let equivalent: KeyEquivalent
        if let key = named[key] {
            equivalent = key
        } else if key.count == 1 {
            equivalent = KeyEquivalent(Character(key.lowercased()))
        } else if let number = Int(key.dropFirst()), let sign = Unicode.Scalar(NSF1FunctionKey + number - 1) {
            equivalent = KeyEquivalent(Character(sign))
        } else {
            return nil
        }
        return KeyboardShortcut(equivalent, modifiers: held, localization: isChosen ? .custom : .automatic)
    }
}

extension View {
    /// Makes an item in the menu bar listen for the shortcut of its command.
    func menuKey(_ command: KeyCommand, _ keys: KeyMap) -> some View {
        keyboardShortcut(keys.menuKey(for: command)?.menuShortcut(isChosen: keys.isChanged(command)))
    }
}

extension View {
    /// The tip of a button, with the key that does the same.
    func tip(_ words: String, _ command: KeyCommand, in place: KeyPlace? = nil) -> some View { modifier(CommandTip(words: words, command: command, place: place)) }
}

extension KeyMap {
    /// What to press for the newest photo, or to get back. With Full Keyboard Access, Tab goes from one control to the next.
    @MainActor
    func switchKey(isBack: Bool) -> Shortcut? {
        shortcuts(for: .switchView).first { !NSApplication.shared.isFullKeyboardAccessEnabled || $0.single != KeyStroke("Tab") } ?? shortcut(for: isBack ? .liveView : .newestPhoto)
    }

    /// "Press P on a photo to pick it.", as long as there is a key for it.
    func advice(_ rest: String, _ command: KeyCommand, else other: String) -> String { shortcut(for: command).map { loc("Press \($0.title) \(rest)") } ?? other }
}

private struct CommandTip: ViewModifier {
    let words: String
    let command: KeyCommand
    let place: KeyPlace?
    @Environment(\.keys) private var keys

    func body(content: Content) -> some View { content.help(keys.tip(words, command, in: place)) }
}

/// The key of a command, on the control that does the same. Nothing if it has none.
struct CommandKey: View {
    let command: KeyCommand
    var place: KeyPlace?
    @Environment(\.keys) private var keys

    var body: some View {
        if let shortcut = keys.shortcut(for: command, in: place) { KeyCaps(shortcut: shortcut).allowsHitTesting(false).accessibilityHidden(true) }
    }
}

/// The keys of a shortcut, one cap for each press.
struct KeyCaps: View {
    let shortcut: Shortcut

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(shortcut.strokes.enumerated()), id: \.offset) { index, stroke in
                if index > 0 { Text("then").font(Theme.text(11)).foregroundStyle(.secondary) }
                KeyCap(key: stroke.title)
            }
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(shortcut.words)
    }
}
