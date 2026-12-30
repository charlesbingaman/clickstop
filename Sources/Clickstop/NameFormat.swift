import AppKit
import Library
import Shoots
import SwiftUI
import Words

extension ShootBook {
    /// Names a photo that has just arrived. It is read first if its name says something about it.
    /// - Parameters:
    ///   - taken: used for a movie, which does not say it in a way the app reads.
    ///   - camera: the same. Used for a photo too if a second body of its model is connected, as in "Canon EOS R5 (2)".
    func fileName(for place: Place, at file: URL, taken: Date? = nil, camera: String? = nil) async -> String {
        guard place.slot != nil else { return place.fileName }
        var details = await Self.details(of: file)
        details.taken = details.taken ?? taken
        if details.camera == nil || camera?.hasSuffix(")") == true { details.camera = camera ?? details.camera }
        return name(of: place, details)
    }

    nonisolated static func details(of file: URL) async -> NameDetails {
        let facts = PhotoFile(file)?.facts ?? PhotoFacts()
        return NameDetails(taken: facts.taken, camera: facts.camera, iso: facts.iso, shutter: facts.shutter, aperture: facts.aperture)
    }
}

/// Puts the names of folders and files together, with one click back to the standard.
struct NameFormatRows: View {
    @ObservedObject var shoots: ShootBook
    /// How a folder and a photo look with these names, where nothing else shows it.
    var example: (() -> String)?

    @Environment(\.undoManager) private var undoManager
    /// Which of the two patterns a token from the list goes to.
    @StateObject private var pen = PatternPen()

    var body: some View {
        // Not labeled content, which gives the two fields different widths.
        row(loc("Folder")) {
            Text(Shoot.folderDate(Shoot.day(of: Date()))).monospacedDigit().foregroundStyle(.secondary)
                .help("Every folder starts with the date")
            PatternField(loc("Folder name"), pattern: $shoots.naming.folder, tokens: NameToken.forFolders, pen: pen)
        }
        row(loc("Photo")) {
            PatternField(loc("File name"), pattern: $shoots.naming.file, tokens: NameToken.allCases, pen: pen, isFirst: true)
        }
        if let example {
            row(loc("Next", "photo")) { Text(example()).font(.title3).monospacedDigit().fixedSize(horizontal: false, vertical: true) }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Click a part to add it, or drag it into a name. You can type between the parts.").foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 0) {
                ForEach(NameToken.allCases, id: \.self) { token in
                    TokenChip(token: token) { pen.add(token) }.disabled(!pen.tokens.contains(token))
                }
            }
        }
        if !shoots.naming.file.tellsPhotosApart {
            Label("Photos with the same name get -2, -3 and so on. A camera number or a counter tells them apart.", systemImage: "info.circle")
                .foregroundStyle(.secondary)
        }
        if !shoots.naming.folder.contains(.shoot) {
            Label("Without the shoot name, shoots of the same day can share a folder.", systemImage: "info.circle").foregroundStyle(.secondary)
        }
        if shoots.naming.file.contains(.counter) { counter }
        LabeledContent {
            Button("Use Standard Names") { shoots.use(.standard, loc("Use Standard Names"), undo: undoManager) }.disabled(shoots.naming == .standard)
        } label: {
            Text("Standard")
            Text(verbatim: "2026.12.24_Pears_0156")
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 6) {
            Text(title).frame(width: 64, alignment: .leading).accessibilityHidden(true)
            content()
        }
    }

    @ViewBuilder private var counter: some View {
        Picker("Counter", selection: $shoots.naming.restartsInEachShoot) {
            Text("Goes on through all shoots").tag(false)
            Text("Starts again in each shoot").tag(true)
        }
        LabeledContent("Starts at") {
            HStack {
                TextField("Starts at", value: Binding(get: { shoots.naming.counterStart }, set: { shoots.naming.counterStart = min(max($0, 0), 9_999_999) }),
                          format: .number.grouping(.never))
                    .labelsHidden().frame(width: 80).multilineTextAlignment(.trailing).monospacedDigit()
                Button("Restart Counter", action: shoots.restartCounter).disabled(shoots.nextCount == shoots.naming.counterStart)
                    .help("The next photo gets the first number. No photo is replaced.")
            }
        }
        Stepper(value: $shoots.naming.counterDigits, in: 1...8) {
            LabeledContent("Digits", value: shoots.naming.counterDigits.formatted())
        }
    }
}

/// A part of a name in the list. It can be clicked, dragged, or pressed with the Space bar.
private struct TokenChip: View {
    let token: NameToken
    let add: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Text(token.title)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 28)
            .background(.tint.opacity(isEnabled ? 0.28 : 0.1), in: Capsule())
            // Large enough for a finger, also between the lines.
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.5)
            .onTapGesture(perform: press)
            .draggable(token.text) { Text(token.title).padding(.horizontal, 10).frame(height: 28).background(.tint, in: Capsule()) }
            .focusable(isEnabled, interactions: .activate)
            .pressedByKeys(corner: 14, press: press)
            .onKeyPress(keys: [.space, .return]) { _ in
                press()
                return .handled
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Adds it to the name")
            .accessibilityAction(.default, press)
    }

    private func press() { if isEnabled { add() } }
}

/// Remembers which pattern was edited last.
@MainActor
final class PatternPen: ObservableObject {
    /// What fits into that pattern.
    @Published fileprivate(set) var tokens = NameToken.allCases
    fileprivate weak var view: PatternTextView?

    fileprivate func take(_ view: PatternTextView) {
        self.view = view
        if tokens != view.tokens { tokens = view.tokens }
    }

    func add(_ token: NameToken) { view?.add(token) }
}

/// A line of text in which the parts that are filled in show as capsules.
private struct PatternField: View {
    let title: String
    @Binding var pattern: NamePattern
    let tokens: [NameToken]
    let pen: PatternPen
    let isFirst: Bool

    @ViewState private var isEditing = false

    init(_ title: String, pattern: Binding<NamePattern>, tokens: [NameToken], pen: PatternPen, isFirst: Bool = false) {
        (self.title, _pattern, self.tokens, self.pen, self.isFirst) = (title, pattern, tokens, pen, isFirst)
    }

    var body: some View {
        PatternEditor(title: title, pattern: $pattern, isEditing: $isEditing, tokens: tokens, pen: pen, isFirst: isFirst)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(isEditing ? Color(nsColor: .keyboardFocusIndicatorColor) : Color(nsColor: .separatorColor), lineWidth: isEditing ? 3 : 1)
            }
            .frame(maxWidth: .infinity)
    }
}

private struct PatternEditor: NSViewRepresentable {
    let title: String
    @Binding var pattern: NamePattern
    @Binding var isEditing: Bool
    let tokens: [NameToken]
    let pen: PatternPen
    let isFirst: Bool

    func makeNSView(context: Context) -> PatternTextView {
        let view = PatternTextView()
        view.tokens = tokens
        view.title = title
        view.isFirst = isFirst
        view.show(pattern.text)
        if isFirst { DispatchQueue.main.async { if pen.view == nil { pen.take(view) } } }
        return view
    }

    func updateNSView(_ view: PatternTextView, context: Context) {
        view.onChange = { pattern.text = $0 }
        view.onFocus = { isOn in
            // Not while SwiftUI is drawing, which is when a view that goes away loses the focus.
            DispatchQueue.main.async {
                isEditing = isOn
                if isOn { pen.take(view) }
            }
        }
        if view.pattern != pattern.text { view.show(pattern.text) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PatternTextView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max($0, 60) : 300 } ?? 300
        return CGSize(width: width, height: nsView.height(for: width))
    }
}

/// Everywhere outside, a part is written as "{shoot}": that is what is dragged, copied and pasted, and it can be typed too.
final class PatternTextView: NSTextView, TabLeaves {
    fileprivate var tokens = NameToken.allCases
    fileprivate var onChange: (String) -> Void = { _ in }
    fileprivate var onFocus: (Bool) -> Void = { _ in }
    fileprivate var title = ""
    /// Whether it has the cursor when its window opens.
    fileprivate var isFirst = false
    private var isTidying = false
    private static let lineHeight: CGFloat = 24
    /// A capsule reaches a little below the letters, and makes its line that much higher.
    private static let fullLineHeight: CGFloat = 25.5

    private static let look: [NSAttributedString.Key: Any] = {
        let line = NSMutableParagraphStyle()
        (line.minimumLineHeight, line.maximumLineHeight) = (lineHeight, lineHeight)
        return [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: line]
    }()

    convenience init() {
        self.init(frame: CGRect(x: 0, y: 0, width: 300, height: Self.fullLineHeight))
        isRichText = true
        importsGraphics = false
        // The text view's own Undo loses its place when a pasted "{shoot}" turns into a capsule. See noteChange().
        allowsUndo = false
        drawsBackground = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        typingAttributes = Self.look
        // Nothing may turn "--" into a dash, or correct a name.
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        usesFontPanel = false
        usesRuler = false
    }

    // MARK: Pattern

    var pattern: String { pattern(in: NSRange(location: 0, length: textStorage?.length ?? 0)) }

    private func pattern(in range: NSRange) -> String {
        guard let textStorage else { return "" }
        var text = ""
        textStorage.enumerateAttribute(.attachment, in: range) { value, range, _ in
            if let token = (value as? TokenAttachment)?.token { text += token.text } else {
                text += (textStorage.string as NSString).substring(with: range).replacingOccurrences(of: "\u{FFFC}", with: "")
            }
        }
        return text
    }

    /// Shows a name that was changed elsewhere, so what was typed before cannot be undone here any more.
    fileprivate func show(_ pattern: String) {
        undoer?.removeAllActions(withTarget: self)
        replaceAll(with: pattern)
    }

    private func replaceAll(with pattern: String) {
        isTidying = true
        textStorage?.setAttributedString(Self.drawn(pattern))
        isTidying = false
        typingAttributes = Self.look
        setSelectedRange(NSRange(location: textStorage?.length ?? 0, length: 0))
        noted = self.pattern
        typedTo = nil
        describe()
        invalidateIntrinsicContentSize()
    }

    /// VoiceOver cannot look into a capsule, so the name is read out with the field.
    private func describe() {
        let parts = NamePattern(noted).pieces.map { piece in
            switch piece {
            case .text(let plain): plain
            case .token(let token): " \(token.title) "
            }
        }
        setAccessibilityLabel("\(title): \(parts.joined())")
    }

    // MARK: Undo

    /// Asked of the window, because a text view that leaves Undo to others says it has none.
    private var undoer: UndoManager? { window?.undoManager }
    /// The name as Undo last knew it.
    private var noted = ""
    /// Where the cursor was after a typed letter. Letters typed in a row are undone together.
    private var typedTo: Int?

    private func noteChange(wasTidied: Bool, length before: Int) {
        let now = pattern
        guard now != noted else { return }
        let cursor = selectedRange(), length = textStorage?.length ?? 0
        let isTyped = !wasTidied && length == before + 1 && cursor.length == 0 && inserted != "\u{FFFC}"
        if !(isTyped && typedTo == cursor.location - 1) { canUndo(to: noted) }
        typedTo = isTyped ? cursor.location : nil
        noted = now
        describe()
    }

    private func canUndo(to before: String) {
        undoer?.registerUndo(withTarget: self) { view in
            MainActor.assumeIsolated {
                view.canUndo(to: view.noted)
                view.replaceAll(with: before)
                view.onChange(before)
            }
        }
        undoer?.setActionName(loc("Change \(title)"))
    }

    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        if new == nil { undoer?.removeAllActions(withTarget: self) }
    }

    private static func drawn(_ pattern: String) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for piece in NamePattern(pattern).pieces {
            switch piece {
            case .text(let plain): text.append(NSAttributedString(string: plain, attributes: look))
            case .token(let token): text.append(drawn(token))
            }
        }
        return text
    }

    private static func drawn(_ token: NameToken) -> NSAttributedString {
        let text = NSMutableAttributedString(attachment: TokenAttachment(token))
        text.addAttributes(look, range: NSRange(location: 0, length: text.length))
        return text
    }

    fileprivate func height(for width: CGFloat) -> CGFloat {
        let text = textStorage.map { $0.length > 0 ? NSAttributedString(attributedString: $0) : NSAttributedString(string: " ", attributes: Self.look) }
        let size = text?.boundingRect(with: CGSize(width: width, height: 1000), options: [.usesLineFragmentOrigin]).height ?? Self.lineHeight
        let lines = max(1, ((size - 1) / Self.fullLineHeight).rounded(.up))
        return (lines * Self.fullLineHeight).rounded(.up)
    }

    /// Puts a part where the cursor is, or at the end if there never was one.
    func add(_ token: NameToken) {
        guard tokens.contains(token), let textStorage else { return }
        let range = hasCursor ? selectedRange() : NSRange(location: textStorage.length, length: 0)
        guard shouldChangeText(in: range, replacementString: "\u{FFFC}") else { return }
        textStorage.replaceCharacters(in: range, with: Self.drawn(token))
        didChangeText()
        setSelectedRange(NSRange(location: range.location + 1, length: 0))
        window?.makeFirstResponder(self)
    }

    private var hasCursor = false

    /// Turns "{shoot}" into its capsule, however it got here, and takes out what cannot be in this name.
    override func didChangeText() {
        super.didChangeText()
        // Letters that are still being put together, as in Japanese, are left alone.
        guard !isTidying, !hasMarkedText(), let textStorage else { return }
        isTidying = true
        var wasTidied = false
        let before = lengthBefore
        // From the end, so that the places before stay true.
        let found = (textStorage.string as NSString)
        for match in Self.written.matches(in: textStorage.string, range: NSRange(location: 0, length: found.length)).reversed() {
            let word = found.substring(with: match.range)
            let token = NameToken(rawValue: String(word.dropFirst().dropLast()))
            if token == nil, word.hasPrefix("{") { continue }
            let new = token.flatMap { tokens.contains($0) ? Self.drawn($0) : nil } ?? NSAttributedString()
            guard shouldChangeText(in: match.range, replacementString: new.string) else { continue }
            textStorage.replaceCharacters(in: match.range, with: new)
            super.didChangeText()
            wasTidied = true
        }
        isTidying = false
        typingAttributes = Self.look
        noteChange(wasTidied: wasTidied, length: before)
        onChange(pattern)
    }

    private var lengthBefore = 0
    private var inserted: String?
    override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        if !isTidying { (lengthBefore, inserted) = (textStorage?.length ?? 0, replacementString) }
        return super.shouldChangeText(in: range, replacementString: replacementString)
    }

    private static let written = try! NSRegularExpression(pattern: #"\{[a-z]+\}|[\n\r\t/:]"#)

    // MARK: Pasteboard

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    /// Has to be said as well, or nothing can be dropped here.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [.string] }
    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        type == .string && board.setString(pattern(in: selectedRange()), forType: .string)
    }

    // MARK: Keys and clicks

    override func insertNewline(_ sender: Any?) { window?.makeFirstResponder(nil) }
    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(self) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(self) }

    /// A window that opens gives its cursor to the first field that takes it. That should be the photo's name, which is lower down.
    private var isReady = false
    override var acceptsFirstResponder: Bool { (isFirst || isReady) && super.acceptsFirstResponder }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        isReady = false
        guard window != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.isReady = true }
    }

    override func becomeFirstResponder() -> Bool {
        let isTaken = super.becomeFirstResponder()
        if isTaken { (hasCursor, _) = (true, onFocus(true)) }
        return isTaken
    }

    override func resignFirstResponder() -> Bool {
        let isGiven = super.resignFirstResponder()
        if isGiven { (typedTo, _) = (nil, onFocus(false)) }
        return isGiven
    }

    /// A click on a capsule selects it, so that it can be dragged elsewhere or deleted.
    override func mouseDown(with event: NSEvent) {
        isReady = true
        let place = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: place)
        let hit = [index, index - 1].first { index in
            guard let textStorage, textStorage.length > 0, (0..<textStorage.length).contains(index),
                  textStorage.attribute(.attachment, at: index, effectiveRange: nil) is TokenAttachment, let window else { return false }
            let frame = window.convertFromScreen(firstRect(forCharacterRange: NSRange(location: index, length: 1), actualRange: nil))
            return convert(frame, from: nil).contains(place)
        }
        guard let hit else { return super.mouseDown(with: event) }
        window?.makeFirstResponder(self)
        let range = NSRange(location: hit, length: 1), before = pattern
        setSelectedRange(range)
        super.mouseDown(with: event)
        // Without a drag, the click has put the cursor beside it.
        if before == pattern { setSelectedRange(range) }
    }
}

/// A part of a name, drawn as a capsule.
private final class TokenAttachment: NSTextAttachment {
    let token: NameToken

    init(_ token: NameToken) {
        self.token = token
        super.init(data: nil, ofType: nil)
        let title = NSAttributedString(string: token.title, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor])
        let text = title.size(), size = CGSize(width: ceil(text.width) + 16, height: 18)
        // Drawn anew each time, so that it follows light and dark and the accent color.
        let picture = NSImage(size: size, flipped: false) { frame in
            NSColor.controlAccentColor.withAlphaComponent(0.4).setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 1, dy: 0), xRadius: 9, yRadius: 9).fill()
            title.draw(at: CGPoint(x: 8, y: (frame.height - text.height) / 2))
            return true
        }
        picture.accessibilityDescription = token.title
        image = picture
        bounds = CGRect(x: 0, y: -4.5, width: size.width, height: size.height)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Never archived") }
}
