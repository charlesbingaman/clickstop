import AppKit
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

extension ToolSymbol {
    static let adjust = "slider.horizontal.below.sun.max", crop = "crop", gray = "eyedropper"
}

/// Exposure, white balance and crop, beside the photo. A look for the screen and for finished copies, never written into the photo.
///
/// It is there for every photo one steps to, so its parts are only drawn again when what they show is another.
struct AdjustCard: View {
    @ObservedObject var desk: PhotoDesk
    /// For the marks, which a change by undo goes through.
    @ObservedObject var marks: MarkBook
    let item: CullItem
    /// Along the bottom of the window: the sliders stand beside the rest.
    var isLow = false

    var body: some View {
        Group {
            if isLow {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        title
                        AdjustButtons(desk: desk, isLow: true).equatable().padding(.leading, -8)
                        AdjustFoot(desk: desk).equatable().controlSize(.small)
                    }
                    .fixedSize()
                    VStack(spacing: 0) { sliders }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 0) {
                        title
                        Spacer()
                        AdjustButtons(desk: desk).equatable()
                    }
                    sliders
                    AdjustFoot(desk: desk).equatable().padding(.top, 6)
                    if desk.lookForNew != nil {
                        Divider().padding(.vertical, 6)
                        HStack(alignment: .firstTextBaseline) {
                            Text(loc("New photos get \(desk.lookForNew?.look.words ?? "")")).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button("Stop") { desk.useForNewPhotos(false) }
                        }
                        .accessibilityElement(children: .contain)
                    }
                }
            }
        }
        .font(Theme.text(12))
        .padding(.horizontal, 14).padding(.top, isLow ? 10 : 6).padding(.bottom, isLow ? 6 : 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Adjust")
        // The first change is then as quick as the next ones.
        .task(id: item.rawFile) { desk.openRaw() }
    }

    private var title: some View { Text("Adjust").font(Theme.text(13, .semibold)).accessibilityAddTraits(.isHeader) }

    private var sliders: some View {
        ForEach(PhotoDesk.Slider.allCases, id: \.self) { AdjustRow(desk: desk, slider: $0).equatable() }
    }
}

/// The eyedropper, the crop, and the look for other photos.
private struct AdjustButtons: View, Equatable {
    private struct Shown: Equatable { let isPicking, isCropping, takesNew, isForNew, isEmpty: Bool; let group, all: Int }

    /// Not watched as a whole.
    let desk: PhotoDesk
    let isLow: Bool
    private let shown: Shown
    @Environment(\.keys) private var keys

    init(desk: PhotoDesk, isLow: Bool = false) {
        (self.desk, self.isLow) = (desk, isLow)
        shown = Shown(isPicking: desk.isPickingGray, isCropping: desk.cropping != nil, takesNew: desk.takesNewPhotos, isForNew: desk.lookForNew != nil,
                      isEmpty: desk.adjustment.isEmpty, group: desk.current.map { desk.group(of: $0.id).count } ?? 0, all: desk.items.count)
    }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.desk === b.desk && a.isLow == b.isLow && a.shown == b.shown }

    var body: some View {
        HStack(spacing: 0) {
            button(loc("Click something gray in the photo"), ToolSymbol.gray, isOn: shown.isPicking, action: desk.togglePickingGray)
            button(loc("Crop"), ToolSymbol.crop, .crop, isOn: shown.isCropping, action: desk.toggleCropping)
            more
        }
    }

    private var more: some View {
        Menu {
            Button(loc("Apply to Its Group of \(shown.group)")) { if let photo = desk.current { desk.giveLook(to: desk.group(of: photo.id)) } }.disabled(shown.group < 2)
            Button(loc("Apply to All \(shown.all) Photos")) { desk.giveLook(to: desk.items) }.disabled(shown.all < 2)
            if shown.takesNew {
                Divider()
                Toggle("Use for New Photos", isOn: Binding(get: { desk.lookForNew != nil }, set: { desk.useForNewPhotos($0) })).disabled(shown.isEmpty && !shown.isForNew)
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 14, weight: .medium)).frame(width: 34, height: 34).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Give this look to other photos")
        .accessibilityLabel("Give this look to other photos")
    }

    private func button(_ name: String, _ symbol: String, _ command: KeyCommand? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .foregroundStyle(isOn ? AnyShapeStyle(Theme.panel) : AnyShapeStyle(.primary))
                .frame(width: 34, height: 34)
                .background { if isOn { Circle().fill(Theme.ink.opacity(0.85)).frame(width: 28, height: 28) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain))
        .help(command.map { keys.tip(name, $0, in: .photo) } ?? name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Back to the photo as it was taken, for a look or for good.
private struct AdjustFoot: View, Equatable {
    private struct Shown: Equatable { let isOriginal, changesLight, isEmpty: Bool }

    /// Not watched as a whole.
    let desk: PhotoDesk
    private let shown: Shown

    init(desk: PhotoDesk) {
        self.desk = desk
        let look = desk.adjustment
        shown = Shown(isOriginal: desk.showsOriginal, changesLight: look.changesLight, isEmpty: look.isEmpty)
    }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.desk === b.desk && a.shown == b.shown }

    var body: some View {
        HStack {
            Toggle("Original", isOn: Binding(get: { desk.showsOriginal }, set: { _ in desk.toggleOriginal() }))
                .toggleStyle(.button).disabled(!shown.changesLight)
                .tip(loc("Show exposure and colors as the camera made them"), .showOriginal)
            Spacer()
            Button("Reset") { desk.resetAdjustment() }.disabled(shown.isEmpty)
                .help("Remove exposure, white balance and crop")
        }
        .buttonStyle(.keyed(.automatic))
    }
}

/// One slider with its name and its number.
private struct AdjustRow: View, Equatable {
    private struct Shown: Equatable {
        let value, start: Double
        let range: ClosedRange<Double>
        let words: String
        let isRaw, isOff: Bool
    }

    /// Not watched as a whole.
    let desk: PhotoDesk
    let slider: PhotoDesk.Slider
    private let shown: Shown
    @Environment(\.keys) private var keys

    init(desk: PhotoDesk, slider: PhotoDesk.Slider) {
        (self.desk, self.slider) = (desk, slider)
        shown = Shown(value: desk.value(of: slider), start: desk.start(of: slider), range: desk.range(of: slider), words: desk.words(for: slider),
                      isRaw: desk.isRaw, isOff: desk.isFindingLight && slider != .exposure)
    }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.desk === b.desk && a.slider == b.slider && a.shown == b.shown }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(loc(key: slider.rawValue)).foregroundStyle(Theme.soft).frame(width: 56, height: 28, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { desk.resetAdjustment(slider) }
                .accessibilityHidden(true)
            LookSlider(value: shown.value, start: shown.start, range: shown.range, isReciprocal: slider == .temperature && shown.isRaw, scale: scale,
                       name: slider.name, words: shown.words) {
                desk.drag(slider, to: $0, isHeld: $1)
            } letGo: { desk.letGo() }
            .frame(height: LookSlider.height)
            LookValue(name: slider.name, words: shown.words, isChanged: shown.value != shown.start) { desk.adjust(slider, to: $0); desk.letGo() }
        }
        .disabled(shown.isOff)
        .frame(height: LookSlider.height)
        .contentShape(Rectangle())
        .background(PlaceFinder(place: desk.sliderPlaces[slider]!))
        .help(tip)
    }

    private var scale: LookSlider.Scale {
        switch slider {
        case .exposure: .stops
        case .temperature: .colors(.systemBlue, .systemYellow)
        case .tint: .colors(.systemGreen, .systemPink)
        }
    }

    /// "Scroll here for thirds of a stop, double-click the name for 0 ([ and ])"
    private var tip: String {
        let pair: [KeyCommand] = switch slider { case .exposure: [.darker, .brighter]; case .temperature: [.cooler, .warmer]; case .tint: [] }
        let names = pair.compactMap { keys.shortcut(for: $0)?.title }
        let start = slider == .exposure || !shown.isRaw ? "0" : loc("as shot")
        return (slider == .exposure ? loc("Scroll here for thirds of a stop") : loc("Scroll here to change it")) + loc(", click the number to type one, double-click the name for \(start)")
            + (names.isEmpty ? "" : " (\(both(names)))")
    }
}

/// The number beside a slider. A click makes it a field.
private struct LookValue: View {
    let name: String
    let words: String
    let isChanged: Bool
    let change: (Double) -> Void

    @ViewState private var text: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if text != nil {
                TextField(name, text: Binding(get: { text ?? "" }, set: { text = $0 }))
                    .labelsHidden().textFieldStyle(.plain).multilineTextAlignment(.trailing)
                    .padding(.horizontal, 4).frame(height: 22)
                    .background(Theme.ink.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                    .focused($isFocused)
                    .onSubmit {
                        if let number = text.flatMap(PhotoAdjustment.number) { change(number) }
                        text = nil
                    }
                    .onExitCommand { text = nil }
                    .onChange(of: isFocused) { _, isFocused in if !isFocused { text = nil } }
                    .onAppear { isFocused = true }
            } else {
                Button { text = words.replacingOccurrences(of: " K", with: "") } label: {
                    Text(words).monospacedDigit().foregroundStyle(isChanged ? Theme.ink : Theme.soft).lineLimit(1).fixedSize()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.keyed(.plain))
                .accessibilityLabel(loc("Type a number for \(name)")).accessibilityValue(words)
            }
        }
        .frame(width: 58, height: 28)
    }
}

/// The Mac's own slider with a scale below it. SwiftUI's fills up from its left end on every system, as if nothing were a value of its own.
private struct LookSlider: NSViewRepresentable {
    enum Scale: Equatable {
        /// A mark and a number for each stop.
        case stops
        /// What either end looks like.
        case colors(NSColor, NSColor)
    }

    let value: Double
    /// Where it stands without a change.
    let start: Double
    let range: ClosedRange<Double>
    /// Kelvin go by their reciprocal: from 3,000 to 3,500 is as far for the eye as from 6,000 to 8,400.
    let isReciprocal: Bool
    let scale: Scale
    let name: String
    let words: String
    /// The new value, and whether it is still held.
    let change: (Double, Bool) -> Void
    let letGo: () -> Void

    static let height: CGFloat = 44

    final class Slider: NSSlider {
        var change: (Double, Bool) -> Void = { _, _ in }
        var letGo: () -> Void = {}
        private var isHeld = false

        override func mouseDown(with event: NSEvent) {
            isHeld = true
            // Comes back when the button is up.
            super.mouseDown(with: event)
            isHeld = false
            letGo()
        }

        @objc func moved() { change(doubleValue, isHeld) }
    }

    /// The slider, and its scale below.
    final class Scaled: NSView {
        let slider = Slider()
        var scale = Scale.stops { didSet { if scale != oldValue { needsDisplay = true } } }
        /// The knob's middle stops this far from either end. AppKit has no right answer: `rectOfTickMark` leaves it out since macOS 26.
        private static let inset: CGFloat = 10

        override var isFlipped: Bool { true }

        override init(frame: NSRect) {
            super.init(frame: frame)
            addSubview(slider)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            slider.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 28)
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            switch scale {
            case .stops:
                let most = Int(PhotoAdjustment.exposures.upperBound), step = (bounds.width - 2 * Self.inset) / CGFloat(2 * most)
                for stop in -most...most {
                    let isZero = stop == 0, middle = bounds.midX + CGFloat(stop) * step
                    (isZero ? NSColor.labelColor : .secondaryLabelColor).setFill()
                    CGRect(x: middle - 0.5, y: 25, width: 1, height: 5).fill()
                    let text = NSAttributedString(string: "\(abs(stop))", attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: isZero ? .semibold : .regular),
                        .foregroundColor: isZero ? NSColor.labelColor : .secondaryLabelColor,
                    ])
                    text.draw(at: CGPoint(x: middle - text.size().width / 2, y: 31))
                }
            case .colors(let low, let high):
                let line = CGRect(x: Self.inset, y: 31, width: bounds.width - 2 * Self.inset, height: 3)
                NSGradient(colors: [low, .init(white: 0.75, alpha: 1), high])?.draw(in: NSBezierPath(roundedRect: line, xRadius: 1.5, yRadius: 1.5), angle: 0)
            }
        }
    }

    private func place(_ value: Double) -> Double { isReciprocal ? -1e6 / value : value }

    func makeNSView(context: Context) -> Scaled {
        let view = Scaled(), slider = view.slider
        slider.isContinuous = true
        (slider.target, slider.action) = (slider, #selector(Slider.moved))
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        slider.setAccessibilityLabel(name)
        return view
    }

    func updateNSView(_ view: Scaled, context: Context) {
        let slider = view.slider, isReciprocal = isReciprocal, change = change
        view.scale = scale
        slider.change = { change(isReciprocal ? -1e6 / $0 : $0, $1) }
        slider.letGo = letGo
        let (low, high) = (place(range.lowerBound), place(range.upperBound))
        if slider.minValue != low || slider.maxValue != high { (slider.minValue, slider.maxValue) = (low, high) }
        if #available(macOS 26, *), slider.neutralValue != place(start) { slider.neutralValue = place(start) }
        if slider.doubleValue != place(value) { slider.doubleValue = place(value) }
        slider.setAccessibilityValueDescription(words)
    }
}

// MARK: Cropping

/// The frame of a crop over the whole photo: its edges, corners and inside can be dragged.
struct CropEditor: View {
    @ObservedObject var desk: PhotoDesk
    /// Where the photo lies.
    let frame: CGRect

    @ViewState private var held: (grip: CropBox.Grip, box: CropBox)?

    var body: some View {
        if let box = desk.cropping {
            let area = CGRect(x: frame.minX + box.area.minX * frame.width, y: frame.minY + box.area.minY * frame.height,
                              width: box.area.width * frame.width, height: box.area.height * frame.height)
            Canvas { context, _ in draw(context, area) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if held == nil { held = box.grip(at: drag.startLocation, in: frame).map { (grip: $0, box: box) } }
                        guard let held, frame.width > 0, frame.height > 0 else { return }
                        desk.crop(to: held.box.dragged(held.grip, by: CGSize(width: drag.translation.width / frame.width, height: drag.translation.height / frame.height)))
                    }
                    .onEnded { _ in held = nil })
                .onContinuousHover { hover in
                    if case .active(let place) = hover { cursor(box.grip(at: place, in: frame)).set() } else { NSCursor.arrow.set() }
                }
                .onDisappear { NSCursor.arrow.set() }
                .accessibilityElement()
                .accessibilityLabel("Crop")
                .accessibilityValue(loc("\(Int((box.area.width * 100).rounded())) by \(Int((box.area.height * 100).rounded())) percent of the photo"))
        }
    }

    private func cursor(_ grip: CropBox.Grip?) -> NSCursor {
        guard let grip else { return .arrow }
        if grip == .inside { return held == nil ? .openHand : .closedHand }
        guard #available(macOS 15, *) else { return [.top, .bottom].contains(grip) ? .resizeUpDown : [.left, .right].contains(grip) ? .resizeLeftRight : .crosshair }
        let position: NSCursor.FrameResizePosition = switch grip {
        case .topLeft: .topLeft
        case .top: .top
        case .topRight: .topRight
        case .left, .inside: .left
        case .right: .right
        case .bottomLeft: .bottomLeft
        case .bottom: .bottom
        case .bottomRight: .bottomRight
        }
        return .frameResize(position: position, directions: .all)
    }

    private func draw(_ context: GraphicsContext, _ area: CGRect) {
        var outside = Path(frame)
        outside.addRect(area)
        context.fill(outside, with: .color(.black.opacity(0.6)), style: FillStyle(eoFill: true))
        if held != nil {
            var thirds = Path()
            for part in [1.0 / 3, 2.0 / 3] {
                thirds.move(to: CGPoint(x: area.minX + area.width * part, y: area.minY))
                thirds.addLine(to: CGPoint(x: area.minX + area.width * part, y: area.maxY))
                thirds.move(to: CGPoint(x: area.minX, y: area.minY + area.height * part))
                thirds.addLine(to: CGPoint(x: area.maxX, y: area.minY + area.height * part))
            }
            context.stroke(thirds, with: .color(.white.opacity(0.5)), lineWidth: 1)
        }
        // Dark under light, so that it is seen on any photo.
        context.stroke(Path(area), with: .color(.black.opacity(0.5)), lineWidth: 3)
        context.stroke(Path(area), with: .color(.white), lineWidth: 1)
        let long = min(22, area.width / 3, area.height / 3)
        var corners = Path()
        // Inside the edge, because a wide photo goes as far as the window's.
        let inner = area.insetBy(dx: 2, dy: 2)
        for (x, across) in [(inner.minX, 1.0), (inner.maxX, -1.0)] {
            for (y, down) in [(inner.minY, 1.0), (inner.maxY, -1.0)] {
                corners.move(to: CGPoint(x: x, y: y + down * long))
                corners.addLine(to: CGPoint(x: x, y: y))
                corners.addLine(to: CGPoint(x: x + across * long, y: y))
            }
        }
        context.stroke(corners, with: .color(.black.opacity(0.5)), lineWidth: 6)
        context.stroke(corners, with: .color(.white), lineWidth: 4)
    }
}

/// The shapes, in place of the marking bar while cropping.
struct CropBar: View {
    @ObservedObject var desk: PhotoDesk

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                choice(loc("Original"), desk.originalRatio)
                choice(loc("Free"), nil)
                Divider()
                ForEach(FrameRatio.usual.filter { $0 != desk.originalRatio }, id: \.self) { choice($0.name, $0) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "aspectratio").font(.system(size: 17, weight: .medium))
                    Text(desk.cropRatio.map { $0 == desk.originalRatio ? loc("Original") : $0.name } ?? loc("Free")).font(Theme.text(13)).monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Shape of the crop")
            .accessibilityLabel("Shape of the crop")
            BarButton(name: loc("Upright or wide (X)"), symbol: "rectangle.portrait.rotate", action: desk.flipCrop)
            BarButton(name: loc("The whole photo"), symbol: "arrow.up.left.and.arrow.down.right") { desk.crop(to: CropBox()); desk.chooseCropRatio(nil) }
                .dimmed(desk.cropping?.isWhole != false)
            BarDivider()
            words(loc("Cancel"), weight: .regular, action: desk.cancelCrop).help("Leave the crop as it was (Esc)")
            words(loc("Done"), weight: .semibold, action: desk.finishCrop).help("Keep this crop (Return)")
        }
        .padding(.horizontal, 10)
        .frame(height: 56)
        .floatingGlass(in: Capsule(), isInteractive: true)
    }

    private func choice(_ name: String, _ ratio: FrameRatio?) -> some View {
        Toggle(name, isOn: Binding(get: { desk.cropRatio == ratio }, set: { _ in desk.chooseCropRatio(ratio) }))
    }

    private func words(_ title: String, weight: Font.Weight, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(Theme.text(13, weight)).padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle()) }.buttonStyle(.keyed(.plain))
    }
}

/// Says what the next click is for.
struct GrayPrompt: View {
    let desk: PhotoDesk

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ToolSymbol.gray)
            Text("Click something that should be gray").lineLimit(1)
            Button("Cancel") { desk.isPickingGray = false }.buttonStyle(.keyed(.plain)).underline().fontWeight(.semibold).help("Esc")
        }
        .font(Theme.text(13))
        .padding(.horizontal, 16).frame(height: 36)
        .floatingGlass(in: Capsule())
    }
}

extension PhotoDesk {
    /// The slider under the pointer, for scrolling.
    func slider(at place: CGPoint) -> Slider? {
        guard current != nil, !isOnCard else { return nil }
        return Slider.allCases.first { sliderPlaces[$0]!.frame.contains(place) }
    }

    /// The keys that belong to the crop while it is drawn. Esc is in `stepBack`.
    func pressForCrop(_ event: NSEvent) -> Bool {
        guard let box = cropping, event.isPlain, let key = KeyStroke(event)?.key else { return false }
        let far = event.modifierFlags.contains(.shift) ? 0.05 : 0.005
        func move(_ x: Double, _ y: Double) { crop(to: box.dragged(.inside, by: CGSize(width: x * far, height: y * far))) }
        switch (key, event.charactersIgnoringModifiers) {
        case (loc("Left"), _): move(-1, 0)
        case (loc("Right"), _): move(1, 0)
        case (loc("Up"), _): move(0, -1)
        case (loc("Down"), _): move(0, 1)
        case (loc("Return"), _): finishCrop()
        case ("X", _): if !event.isARepeat { flipCrop() }
        case (_, "+"), (_, "="): crop(to: box.scaled(by: 1.03))
        case (_, "-"): crop(to: box.scaled(by: 1 / 1.03))
        default: return false
        }
        return true
    }
}

extension PhotoFacts.Area {
    /// The same area in what is left of the photo.
    func inside(_ crop: PhotoCrop?) -> PhotoFacts.Area? {
        guard let crop else { return self }
        return crop.inner(CGRect(x: x, y: y, width: width, height: height)).map { PhotoFacts.Area(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }
    }
}

extension Sketch {
    /// The drawing over what is left of a photo, as thick on it as it was drawn.
    func inside(_ crop: PhotoCrop?, of size: CGSize) -> Sketch {
        guard let crop else { return self }
        var sketch = self
        sketch.lines = lines.map { $0.moved(crop.inner, scaled: crop.scale(of: size)) }
        return sketch
    }
}

extension Sketch.Line {
    /// Back to the whole photo.
    func outside(_ crop: PhotoCrop?, of size: CGSize) -> Sketch.Line { crop.map { moved($0.outer, scaled: 1 / $0.scale(of: size)) } ?? self }

    fileprivate func moved(_ move: (CGPoint) -> CGPoint, scaled factor: Double) -> Sketch.Line {
        var line = moved(move)
        line.width *= factor
        return line
    }
}

extension PhotoCrop {
    /// How much longer the long side of the whole photo is than that of what is left. Lines count in parts of it.
    fileprivate func scale(of size: CGSize) -> Double {
        let left = self.size(of: size)
        return max(size.width, size.height) / max(left.width, left.height, 1)
    }
}
