import AppKit
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI

extension ToolSymbol {
    static let adjust = "slider.horizontal.below.sun.max", crop = "crop", gray = "eyedropper"
}

/// Exposure, white balance and crop, beside the photo. A look for the screen and for finished copies, never written into the photo.
struct AdjustCard: View {
    @ObservedObject var desk: PhotoDesk
    /// For the marks, which a change by undo goes through.
    @ObservedObject var marks: MarkBook
    let item: CullItem
    @Environment(\.keys) private var keys

    var body: some View {
        let look = desk.adjustment
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Text("Adjust").font(Theme.text(13, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                button("Click something gray in the photo", ToolSymbol.gray, isOn: desk.isPickingGray, action: desk.togglePickingGray)
                button("Crop", ToolSymbol.crop, .crop, isOn: desk.cropping != nil, action: desk.toggleCropping)
                more(look)
            }
            ForEach(PhotoDesk.Slider.allCases, id: \.self) { slider in row(slider, look[keyPath: slider.path]) }
            HStack {
                Toggle("Original", isOn: Binding(get: { desk.showsOriginal }, set: { _ in desk.toggleOriginal() }))
                    .toggleStyle(.button).disabled(!look.changesLight)
                    .tip("Show exposure and colors as the camera made them", .showOriginal)
                Spacer()
                Button("Reset") { desk.resetAdjustment() }.disabled(look.isEmpty)
                    .help("Remove exposure, white balance and crop")
            }
            .padding(.top, 6)
            if desk.lookForNew != nil {
                Divider().padding(.vertical, 6)
                HStack(alignment: .firstTextBaseline) {
                    Text("New photos get \(desk.lookForNew?.look.words ?? "")").foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Stop") { desk.useForNewPhotos(false) }
                }
                .accessibilityElement(children: .contain)
            }
        }
        .font(Theme.text(12))
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Adjust")
    }

    private func row(_ slider: PhotoDesk.Slider, _ value: Double) -> some View {
        HStack(spacing: 10) {
            Text(slider.rawValue).foregroundStyle(Theme.soft).frame(width: 58, alignment: .leading)
            LookSlider(value: value, range: slider.range, name: slider.rawValue, words: slider.words(value)) { desk.adjust(slider, to: $0, isHeld: $1) } letGo: { desk.letGo() }
            Text(slider.words(value)).monospacedDigit().foregroundStyle(value == 0 ? Theme.soft : Theme.ink).frame(width: 36, alignment: .trailing)
        }
        .frame(height: 32)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { desk.resetAdjustment(slider) }
        .background(PlaceFinder(place: desk.sliderPlaces[slider]!))
        .help(tip(slider))
    }

    /// "Scroll here to change it, double-click its name for 0 ([ and ])"
    private func tip(_ slider: PhotoDesk.Slider) -> String {
        let pair: [KeyCommand] = switch slider { case .exposure: [.darker, .brighter]; case .warmth: [.cooler, .warmer]; case .tint: [] }
        let names = pair.compactMap { keys.shortcut(for: $0)?.title }
        return "Scroll here to change it, double-click its name for 0" + (names.isEmpty ? "" : " (\(names.joined(separator: " and ")))")
    }

    private func more(_ look: PhotoAdjustment) -> some View {
        let group = desk.group(of: item.id)
        return Menu {
            Button("Apply to Its Group of \(group.count)") { desk.giveLook(to: group) }.disabled(group.count < 2)
            Button("Apply to All \(desk.items.count) Photos") { desk.giveLook(to: desk.items) }.disabled(desk.items.count < 2)
            if desk.takesNewPhotos {
                Divider()
                Toggle("Use for New Photos", isOn: Binding(get: { desk.lookForNew != nil }, set: { desk.useForNewPhotos($0) })).disabled(look.isEmpty && desk.lookForNew == nil)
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
        .buttonStyle(.plain)
        .help(command.map { keys.tip(name, $0, in: .photo) } ?? name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The Mac's own slider. SwiftUI's fills up from its left end on every system, as if nothing were a value of its own.
private struct LookSlider: NSViewRepresentable {
    let value: Double
    let range: ClosedRange<Double>
    let name: String
    let words: String
    /// The new value, and whether it is still held.
    let change: (Double, Bool) -> Void
    let letGo: () -> Void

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

    func makeNSView(context: Context) -> Slider {
        let slider = Slider()
        (slider.minValue, slider.maxValue, slider.isContinuous) = (range.lowerBound, range.upperBound, true)
        if #available(macOS 26, *) { slider.neutralValue = 0 }
        (slider.target, slider.action) = (slider, #selector(Slider.moved))
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        slider.setAccessibilityLabel(name)
        return slider
    }

    func updateNSView(_ slider: Slider, context: Context) {
        (slider.change, slider.letGo) = (change, letGo)
        if slider.doubleValue != value { slider.doubleValue = value }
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
                .accessibilityValue("\(Int((box.area.width * 100).rounded())) by \(Int((box.area.height * 100).rounded())) percent of the photo")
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
                choice("Original", desk.originalRatio)
                choice("Free", nil)
                Divider()
                ForEach(FrameRatio.usual.filter { $0 != desk.originalRatio }, id: \.self) { choice($0.name, $0) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "aspectratio").font(.system(size: 17, weight: .medium))
                    Text(desk.cropRatio.map { $0 == desk.originalRatio ? "Original" : $0.name } ?? "Free").font(Theme.text(13)).monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Shape of the crop")
            .accessibilityLabel("Shape of the crop")
            BarButton(name: "Upright or wide (X)", symbol: "rectangle.portrait.rotate", action: desk.flipCrop)
            BarButton(name: "The whole photo", symbol: "arrow.up.left.and.arrow.down.right") { desk.crop(to: CropBox()); desk.chooseCropRatio(nil) }
                .dimmed(desk.cropping?.isWhole != false)
            BarDivider()
            words("Cancel", weight: .regular, action: desk.cancelCrop).help("Leave the crop as it was (Esc)")
            words("Done", weight: .semibold, action: desk.finishCrop).help("Keep this crop (Return)")
        }
        .padding(.horizontal, 10)
        .frame(height: 56)
        .floatingGlass(in: Capsule(), isInteractive: true)
    }

    private func choice(_ name: String, _ ratio: FrameRatio?) -> some View {
        Toggle(name, isOn: Binding(get: { desk.cropRatio == ratio }, set: { _ in desk.chooseCropRatio(ratio) }))
    }

    private func words(_ title: String, weight: Font.Weight, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(Theme.text(13, weight)).padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

/// Says what the next click is for.
struct GrayPrompt: View {
    let desk: PhotoDesk

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ToolSymbol.gray)
            Text("Click something that should be gray").lineLimit(1)
            Button("Cancel") { desk.isPickingGray = false }.buttonStyle(.plain).underline().fontWeight(.semibold).help("Esc")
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
        case ("Left", _): move(-1, 0)
        case ("Right", _): move(1, 0)
        case ("Up", _): move(0, -1)
        case ("Down", _): move(0, 1)
        case ("Return", _): finishCrop()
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
