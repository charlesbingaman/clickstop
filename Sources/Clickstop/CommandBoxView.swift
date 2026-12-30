import AppKit
import CommandBox
import Shortcuts
import SwiftUI
import Words

/// The box itself, over whatever is on screen. The live view stays in sight, because what is typed often changes it.
struct CommandBoxView: View {
    @ObservedObject var box: BoxModel
    @Environment(\.accessibilityReduceMotion) private var movesLess
    @ViewState private var room = CGRect.zero

    /// How far it goes to the side to be right below the bar.
    private var aside: CGFloat {
        guard let middle = box.barMiddle else { return 0 }
        let most = max((room.width - BoxPanel.width) / 2 - 12, 0)
        return min(max(middle - room.midX, -most), most)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { room = $0 }
            if box.isOpen {
                // A click or a touch beside the box closes it, and does nothing else.
                Color.clear.contentShape(Rectangle()).onTapGesture { box.close() }.accessibilityHidden(true)
                BoxPanel(box: box).padding(.top, box.barMiddle == nil ? 28 : 8).padding(.horizontal, 20).offset(x: aside)
                    .transition(movesLess ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            } else if let notice = box.notice {
                // Below what a photo has at the top.
                NoticeLine(notice: notice).padding(.top, 76).padding(.horizontal, 20).transition(.opacity).allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.14), value: box.isOpen)
        .animation(.easeOut(duration: 0.2), value: box.notice)
        // Closed, it is not there at all for the pointer.
        .allowsHitTesting(box.isOpen)
    }
}

private struct NoticeLine: View {
    let notice: BoxModel.Notice

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: notice.isProblem ? "exclamationmark.triangle.fill" : "checkmark").foregroundStyle(notice.isProblem ? Theme.alert : Theme.ink).accessibilityHidden(true)
            Text(notice.words).fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.text(14, .medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .frame(maxWidth: 560)
        .fixedSize(horizontal: true, vertical: false)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct BoxPanel: View {
    @ObservedObject var box: BoxModel

    static let width: CGFloat = 640
    private static let corner: CGFloat = 24

    var body: some View {
        VStack(spacing: 0) {
            if !box.isInBar {
                BoxEntry(box: box, isInBar: false)
                if !box.rows.isEmpty { line }
            }
            if !box.rows.isEmpty {
                BoxRows(box: box)
                line
                hints
            }
        }
        .frame(maxWidth: Self.width)
        // Many small words lie on it, over any photo. Glass alone would leave them to what is below.
        .background(Theme.panel.opacity(0.55), in: RoundedRectangle(cornerRadius: Self.corner))
        .clipShape(RoundedRectangle(cornerRadius: Self.corner))
        .floatingGlass(in: RoundedRectangle(cornerRadius: Self.corner))
        // A click between two lines is no click beside the box.
        .contentShape(RoundedRectangle(cornerRadius: Self.corner))
        .onTapGesture {}
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Command box")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { box.close() }
    }

    private var line: some View { Theme.line.opacity(0.5).frame(height: 1) }

    private var hints: some View {
        HStack(spacing: 16) {
            hint(loc("Return"), loc("do it"))
            if box.text.isEmpty, box.scope == nil { hint("?", loc("see everything you can type")) } else { hint(KeyStroke("Return", .shift).title, loc("do it and type on")) }
            Spacer(minLength: 0)
            hint(loc("Esc"), box.scope == nil ? loc("close") : loc("back"))
        }
        .font(Theme.text(12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .frame(height: 38)
        .accessibilityHidden(true)
    }

    private func hint(_ key: String, _ words: String) -> some View {
        HStack(spacing: 6) {
            KeyCap(key: key)
            Text(words)
        }
    }
}

/// The line to type in: large in the box, or as high as the title bar allows.
struct BoxEntry: View {
    @ObservedObject var box: BoxModel
    let isInBar: Bool

    private var hint: String { box.scope != nil ? loc("Choose or type a value") : isInBar ? loc("Type what you want") : loc("Type what you want, like f8, ISO 100") }

    var body: some View {
        HStack(spacing: isInBar ? 8 : 12) {
            if let scope = box.scope {
                Button { box.leaveScope() } label: {
                    HStack(spacing: 6) {
                        Text(CommandName.title(of: scope))
                        Image(systemName: "xmark").font(Theme.text(isInBar ? 8 : 10, .semibold)).foregroundStyle(.secondary)
                    }
                    .font(Theme.text(isInBar ? 12 : 15, .medium))
                    .padding(.horizontal, isInBar ? 9 : 12)
                    .frame(height: isInBar ? 24 : 32)
                    .background(Theme.ink.opacity(0.12), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.keyed(.plain))
                .fixedSize()
                .help("Back to everything")
                .accessibilityLabel(loc("\(CommandName.title(of: scope)). Back to everything"))
            } else if isInBar {
                BarSign()
            } else {
                Image(systemName: "magnifyingglass").font(Theme.text(20)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            BoxField(box: box, hint: hint, font: isInBar ? .monospacedSystemFont(ofSize: 12.5, weight: .regular) : .systemFont(ofSize: 22)).frame(height: isInBar ? 18 : 30)
        }
        .padding(.leading, isInBar ? (box.scope == nil ? 14 : 6) : 20)
        .padding(.trailing, isInBar ? 14 : 20)
        .frame(height: isInBar ? 36 : 60)
    }
}

private struct BoxRows: View {
    @ObservedObject var box: BoxModel

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                // Everything there is can be listed, too, and then only what is in sight is made.
                Group {
                    if box.rows.count > 40 { LazyVStack(alignment: .leading, spacing: 2) { lines } } else { VStack(alignment: .leading, spacing: 2) { lines } }
                }
                .padding(8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .atMost(height: 430)
            .onChange(of: box.selected) { if box.rows.indices.contains(box.selected) { scroller.scrollTo(box.rows[box.selected].id) } }
            .onChange(of: box.rows.first?.id) { if box.rows.indices.contains(box.selected) { scroller.scrollTo(box.rows[box.selected].id, anchor: .center) } }
        }
    }

    private var lines: some View {
        ForEach(Array(box.rows.enumerated()), id: \.element.id) { index, row in
            if row.group != .found, index == 0 || box.rows[index - 1].group != row.group {
                Text(row.group.title).font(Theme.text(12, .medium)).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, index == 0 ? 4 : 10).padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
            }
            BoxLine(row: row, isChosen: index == box.selected) { box.run(index, staysOpen: NSEvent.modifierFlags.contains(.shift)) }.id(row.id)
        }
    }
}

private struct BoxLine: View {
    let row: BoxRow
    let isChosen: Bool
    let run: () -> Void
    @ViewState private var isPointedAt = false

    /// What someone has to know comes before what is only good to know.
    private var second: String? { row.note ?? (isWide ? row.detail : nil) }
    /// The line that was read from a sentence has the room to say what it changes.
    private var isWide: Bool { row.isSentence }

    var body: some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: row.symbol).font(Theme.text(16)).frame(width: 26).foregroundStyle(isChosen ? .primary : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title).font(Theme.text(15, isWide ? .semibold : .regular)).lineLimit(isWide ? 3 : 1).multilineTextAlignment(.leading)
                    if let second { Text(second).font(Theme.text(row.isAnswer ? 13 : 12)).foregroundStyle(.secondary).lineLimit(row.isAnswer ? 4 : 2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 8)
                if row.isNow { Image(systemName: "checkmark").font(Theme.text(13, .semibold)) } else if !isWide, let detail = row.detail {
                    Text(detail).font(Theme.text(12)).foregroundStyle(.secondary).lineLimit(1)
                }
                if let command = row.command { CommandKey(command: command) }
            }
            .opacity(row.isPossible ? 1 : 0.55)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            // Room enough for a finger.
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isChosen ? Theme.ink.opacity(0.14) : isPointedAt ? Theme.ink.opacity(0.06) : Theme.ink.opacity(0), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.keyed(.plain))
        // Only shown, and not chosen: a box that opens below the pointer must not change what the Return key does.
        .onHover { isPointedAt = $0 }
        .accessibilityLabel([row.title, row.note, row.detail, row.isNow ? loc("now") : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

// MARK: Typing

/// The Mac's own text field. SwiftUI's does not tell apart Return and Shift-Return, and keeps the arrow keys to itself.
private struct BoxField: NSViewRepresentable {
    @ObservedObject var box: BoxModel
    let hint: String
    let font: NSFont
    @Environment(\.looked) private var looked

    /// Takes the cursor as soon as it is in the window.
    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            Task { @MainActor [weak self] in self?.begin() }
        }

        func begin() {
            // A pop-up that has just closed can still have the keyboard.
            if let window, !window.isKeyWindow, NSApp.isActive { window.makeKey() }
            guard let window, window.makeFirstResponder(self), let editor = currentEditor() as? NSTextView else { return }
            // "f8" must not become something else, and what is suggested stands in the list.
            editor.isAutomaticTextReplacementEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isContinuousSpellCheckingEnabled = false
            editor.inlinePredictionType = .no
            // The Mac selects what was typed already, and the next letter would replace it.
            editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let box: BoxModel
        private var watching: NSObjectProtocol?

        init(_ box: BoxModel) {
            self.box = box
            super.init()
            // Another window of the app that comes to the front ends it. Another app does not, so one can look something up.
            watching = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { self?.leave(for: window) }
            }
        }

        /// Only if the keyboard stays there. Some windows of the Mac have it for a blink of an eye.
        private func leave(for window: NSWindow?) {
            guard let own = field?.window, window !== own else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                if self?.field?.window === own, let key = NSApp.keyWindow, key !== own { self?.box.close() }
            }
        }

        deinit { if let watching { NotificationCenter.default.removeObserver(watching) } }

        weak var field: Field?

        func controlTextDidChange(_ note: Notification) { if let field { box.text = field.stringValue } }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveUp(_:)): box.move(-1)
            case #selector(NSResponder.moveDown(_:)): box.move(1)
            case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): box.move(-6)
            case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): box.move(6)
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                box.run(staysOpen: NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
            case #selector(NSResponder.cancelOperation(_:)): box.stepBack()
            case #selector(NSResponder.deleteBackward(_:)) where textView.string.isEmpty && box.scope != nil: box.leaveScope()
            // There is nothing else to go to.
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): box.move(command == #selector(NSResponder.insertTab(_:)) ? 1 : -1)
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(box) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        (field.isBordered, field.drawsBackground, field.focusRingType) = (false, false, .none)
        field.font = font
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.lineBreakMode = .byClipping
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel("Type what you want")
        context.coordinator.field = field
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        if field.stringValue != box.text {
            field.stringValue = box.text
            field.currentEditor()?.selectedRange = NSRange(location: (box.text as NSString).length, length: 0)
        }
        field.textColor = NSColor(Color(looked.tones[.ink]))
        field.placeholderAttributedString = NSAttributedString(string: hint, attributes: [.foregroundColor: NSColor(Color(looked.tones[.soft])), .font: font])
    }
}
