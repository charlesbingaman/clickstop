import AppKit
import Cameras
import ImageIO
import LiveTools
import SwiftUI
import UniformTypeIdentifiers
import Words

/// A picture laid over the live view: the last photo, or a layout that the photo has to fit.
struct PictureOverlay: Codable, Equatable {
    enum Source: String, Codable, CaseIterable { case lastPhoto = "Last Photo", file = "Chosen Picture" }
    enum Blend: String, Codable, CaseIterable {
        case normal = "Normal", multiply = "Multiply", screen = "Screen", difference = "Difference"

        var mode: BlendMode { switch self { case .normal: .normal; case .multiply: .multiply; case .screen: .screen; case .difference: .difference } }
    }

    var source = Source.lastPhoto
    /// The name of our own copy, so that the original can be moved away.
    var file: String?
    var title: String?
    var opacity = 0.45
    var size = 1.0
    /// From the middle, as fractions of the picture.
    var x = 0.0
    var y = 0.0
    var blend = Blend.normal
}

/// Keeps the chosen picture ready to draw, and a copy of its file.
@MainActor
final class OverlayPicture: ObservableObject {
    @Published private(set) var image: CGImage?
    private var file: String?

    private static let folder = Storage.folder.appendingPathComponent("Overlays", isDirectory: true)

    func load(_ choice: PictureOverlay) {
        guard choice.file != file else { return }
        file = choice.file
        image = nil
        guard let file else { return }
        Task {
            let found = await Self.decode(Self.folder.appendingPathComponent(file))
            if self.file == file { image = found }
        }
    }

    /// Copies a file into the app's own folder and returns the name of the copy.
    static func keep(_ url: URL) throws -> String {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: loc("“\(url.lastPathComponent)” is not a picture.")])
        }
        let name = UUID().uuidString + "." + url.pathExtension.lowercased()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(name))
        return name
    }

    static func keep(_ image: CGImage) throws -> String {
        let name = UUID().uuidString + ".jpg"
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let file = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(file, image, nil)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        return name
    }

    nonisolated private static func decode(_ url: URL) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2400,
        ] as CFDictionary)
    }
}

// MARK: Drawing

struct OverlayDrawing: View {
    let overlays: [Overlay]

    var body: some View {
        Canvas { context, size in
            for overlay in overlays where overlay.isOn {
                for points in overlay.strokes(in: size) {
                    var path = Path()
                    path.addLines(points)
                    let dash = overlay.dash
                    // A dark edge keeps a light line visible on a white wall.
                    context.stroke(path, with: .color(.black.opacity(0.5 * overlay.opacity)),
                                   style: StrokeStyle(lineWidth: overlay.width + 1.5, dash: dash))
                    context.stroke(path, with: .color(Color(hex: overlay.color).opacity(overlay.opacity)),
                                   style: StrokeStyle(lineWidth: overlay.width, dash: dash))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension Overlay {
    /// The lengths of a dash and a gap, or nothing for a whole line.
    var dash: [CGFloat] { isDashed ? [width * 5 + 3, width * 3 + 3] : [] }
}

struct CropDrawing: View {
    let crop: CropMask

    var body: some View {
        Canvas { context, size in
            guard let ratio = crop.ratio else { return }
            let inside = ratio.frame(in: size)
            var outside = Path(CGRect(origin: .zero, size: size))
            outside.addRect(inside)
            context.fill(outside, with: .color(.black.opacity(crop.darkness)), style: FillStyle(eoFill: true))
            if crop.hasBorder { context.stroke(Path(inside), with: .color(.white), lineWidth: 1.5) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PictureDrawing: View {
    let choice: PictureOverlay
    let lastPhoto: CGImage?
    @ObservedObject var picture: OverlayPicture

    var body: some View {
        GeometryReader { space in
            if let image = choice.source == .lastPhoto ? lastPhoto : picture.image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .frame(width: space.size.width, height: space.size.height)
                    .scaleEffect(choice.size)
                    .offset(x: choice.x * space.size.width, y: choice.y * space.size.height)
                    .opacity(choice.opacity)
            }
        }
        .clipped()
        .blendMode(choice.blend.mode)
        .allowsHitTesting(false)
    }
}

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    var hex: Int {
        guard let color = NSColor(self).usingColorSpace(.sRGB) else { return 0xFFFFFF }
        func part(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return part(color.redComponent) << 16 | part(color.greenComponent) << 8 | part(color.blueComponent)
    }
}

// MARK: Choosing

private extension ScreenChoices {
    mutating func turnOnGrid(_ isPhoto: Bool) { if isPhoto { cull.showsGuides = true } else { showsGuides = true } }
}

extension ScreenSettings {
    func chooseCrop(_ ratio: FrameRatio?) { change(loc("Change Crop")) { $0.overlaySet.crop.ratio = ratio } }

    func addOverlay(_ kind: Overlay.Kind) {
        change(loc("Add Grid Lines")) {
            $0.overlaySet.overlays.append(Overlay(kind))
            $0.showsGuides = true
        }
        if kind == .lines { editLines() }
    }

    /// - Parameter isPhoto: whether it is wanted on a photo or on the live view, which are switched on apart from each other.
    func showGrid(_ kind: Overlay.Kind, adds: Bool = false, isPhoto: Bool) {
        if kind == .lines, choices.lines.isEmpty { return isPhoto ? () : editLines() }
        change(loc("Change Grid Lines"), isStep: true) {
            $0.overlaySet.show(kind, adds: adds)
            $0.turnOnGrid(isPhoto)
        }
    }

    func showNextGrid(isPhoto: Bool) {
        change(loc("Change Grid Lines"), isStep: true) {
            // The first press brings back what was there.
            if isPhoto ? $0.cull.showsGuides : $0.showsGuides { $0.overlaySet.showNext() }
            $0.turnOnGrid(isPhoto)
        }
    }

    func addSet() {
        change(loc("Add Grid Line Set")) {
            let name = loc("Set \($0.overlaySets.count + 1)")
            $0.overlaySets.append($0.overlaySet.copy(named: name))
            $0.overlayIndex = $0.overlaySets.count - 1
        }
    }

    func removeSet() {
        guard choices.overlaySets.count > 1 else { return }
        change(loc("Delete Grid Line Set")) {
            $0.overlaySets.remove(at: $0.overlayIndex)
            $0.overlayIndex = max(0, $0.overlayIndex - 1)
        }
    }

    /// Lays a picture file over the live view.
    func overlay(_ url: URL) throws {
        let name = try OverlayPicture.keep(url)
        usePicture(name, title: url.deletingPathExtension().lastPathComponent)
    }

    func overlay(_ image: CGImage, title: String) throws { usePicture(try OverlayPicture.keep(image), title: title) }

    private func usePicture(_ name: String, title: String) {
        change(loc("Add Picture")) {
            $0.picture.source = .file
            $0.picture.file = name
            $0.picture.title = title
            ($0.picture.x, $0.picture.y, $0.picture.size) = (0, 0, 1)
            $0.showsLastPhoto = true
        }
    }

    func choosePicture() throws {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.message = loc("Choose a layout or a photo to lay over the live view.")
        panel.prompt = loc("Use Picture")
        if panel.runModal() == .OK, let url = panel.url { try overlay(url) }
    }
}

/// The inspector beside the live view, where every change shows at once.
struct OverlayInspector: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @ViewState private var isRenaming = false
    @ViewState private var name = ""

    var body: some View {
        Form {
            set
            overlays
            crop
            picture
            limits
        }
        .formStyle(.grouped)
        .controlSize(.regular)
    }

    // MARK: Sets

    private var set: some View {
        Section {
            LabeledContent("Set") {
                HStack(spacing: 6) {
                    Picker("Set", selection: $settings.choices.overlayIndex) {
                        ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(index) }
                    }
                    .labelsHidden()
                    Menu("Set Actions", systemImage: "ellipsis.circle") {
                        Button("Rename…", systemImage: "pencil") {
                            name = settings.choices.overlaySet.name
                            isRenaming = true
                        }
                        Button("Duplicate", systemImage: "plus.square.on.square", action: settings.addSet)
                        Divider()
                        Button("Delete", systemImage: "trash", role: .destructive, action: settings.removeSet).disabled(settings.choices.overlaySets.count < 2)
                    }
                    .labelStyle(.iconOnly).menuStyle(.button).buttonStyle(.bordered).menuIndicator(.hidden).fixedSize()
                    .help("Rename, duplicate or delete this set")
                }
            }
            .alert("Rename Grid Line Set", isPresented: $isRenaming) {
                TextField("Name", text: $name)
                Button("Rename") {
                    let new = name.trimmingCharacters(in: .whitespaces)
                    if !new.isEmpty { settings.change(loc("Rename Grid Line Set")) { $0.overlaySet.name = new } }
                }
                .keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) {}
            }
        } header: {
            Text("Grid Lines")
        }
    }

    private var overlays: some View {
        Section {
            ForEach(settings.choices.overlaySet.overlays) { overlay in
                OverlayRow(settings: settings, overlay: Binding(
                    get: { settings.choices.overlaySet.overlays.first { $0.id == overlay.id } ?? overlay },
                    set: { new in
                        settings.change(loc("Change Grid Lines")) { choices in
                            guard let index = choices.overlaySet.overlays.firstIndex(where: { $0.id == overlay.id }) else { return }
                            choices.overlaySet.overlays[index] = new
                        }
                    }), canEditLines: model.hasFrame)
            }
            Menu("Add Grid Lines", systemImage: "plus") {
                ForEach(Overlay.Kind.allCases, id: \.self) { kind in
                    Button(loc(key: kind.rawValue)) { settings.addOverlay(kind) }
                        // One set of own lines is edited at a time.
                        .disabled(kind == .lines && settings.choices.overlaySet.overlays.contains { $0.kind == .lines })
                }
            }
            .fixedSize()
        }
    }

    // MARK: Crop

    private var crop: some View {
        Section("Crop Preview") {
            CropPicker(settings: settings, title: loc("Shape"))
            if settings.choices.overlaySet.crop.ratio != nil {
                RatioFields(ratio: Binding(get: { settings.choices.overlaySet.crop.ratio ?? FrameRatio(1, 1) }, set: settings.chooseCrop))
                percent(loc("Darkness"), settings.edit(\.overlaySet.crop.darkness, loc("Change Crop")), 0...1)
                Toggle("Border", isOn: settings.edit(\.overlaySet.crop.hasBorder, loc("Change Crop")))
            }
        }
    }

    // MARK: Picture

    private var picture: some View {
        Section {
            Toggle("Show picture", isOn: $settings.choices.showsLastPhoto)
            if settings.choices.showsLastPhoto {
                Picker("Picture", selection: settings.edit(\.picture.source, loc("Change Picture"))) {
                    ForEach(PictureOverlay.Source.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
                }
                if settings.choices.picture.source == .file {
                    LabeledContent(settings.choices.picture.title ?? loc("None")) {
                        Button("Choose…") {
                            do { try settings.choosePicture() } catch { model.report(loc("The picture could not be used. \(error.localizedDescription)")) }
                        }
                    }
                }
                percent(loc("Opacity"), settings.edit(\.picture.opacity, loc("Change Picture")), 0...1)
                percent(loc("Size"), settings.edit(\.picture.size, loc("Change Picture")), 0.1...3)
                percent(loc("Across"), settings.edit(\.picture.x, loc("Change Picture")), -1...1)
                percent(loc("Down"), settings.edit(\.picture.y, loc("Change Picture")), -1...1)
                Picker("Blend", selection: settings.edit(\.picture.blend, loc("Change Picture"))) {
                    ForEach(PictureOverlay.Blend.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
                }
                Button("Reset Position") { settings.change(loc("Reset Picture")) { ($0.picture.x, $0.picture.y, $0.picture.size) = (0, 0, 1) } }
            }
        } header: {
            Text("Picture")
        } footer: {
            Text("Drop a layout on the live view to use it. Scroll over the live view to fade it.").formFooter()
        }
    }

    // MARK: Limits

    private var limits: some View {
        Section("Exposure and Focus Marks") {
            amount(loc("Highlights"), settings.edit(\.tools.highlightLimit, loc("Change Highlights")), 60...100)
            amount(loc("Shadows"), settings.edit(\.tools.shadowLimit, loc("Change Shadows")), 0...30)
            Picker("Peaking color", selection: settings.edit(\.tools.peakingColor, loc("Change Peaking"))) {
                ForEach(ImageTools.PeakingColor.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
            }
            Picker("Peaking strength", selection: settings.edit(\.tools.peakingStrength, loc("Change Peaking"))) {
                ForEach(ImageTools.PeakingStrength.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
            }
            Picker("Histogram view", selection: settings.edit(\.scopes.kind, loc("Change Histogram"))) {
                ForEach(ScopeKind.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
            }
            Toggle("Info, with the exposure in large type", isOn: settings.edit(\.showsExposure, loc("Change Info")))
            Picker("Place of the readouts", selection: settings.edit(\.histogramCorner, loc("Change Histogram"))) {
                ForEach(ScreenChoices.Corner.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
            }
        }
    }

    private func percent(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        SliderRow(title: title, value: value, range: range, text: "\(Int((value.wrappedValue * 100).rounded()))%")
    }

    private func amount(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        SliderRow(title: title, value: value, range: range, text: "\(Int(value.wrappedValue.rounded()))%")
    }
}

struct SliderRow: View {
    let title: String
    let value: Binding<Double>
    let range: ClosedRange<Double>
    let text: String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Slider(value: value, in: range).labelsHidden().frame(width: 112).accessibilityLabel(title).accessibilityValue(text)
                Text(text).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
            }
        }
    }
}

/// A whole number with its value next to the arrows.
struct NumberRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text(value.formatted()).monospacedDigit()
                Stepper(title, value: $value, in: range).labelsHidden()
            }
        }
    }
}

/// One overlay: a switch, and behind it everything that can be changed about it.
private struct OverlayRow: View {
    @ObservedObject var settings: ScreenSettings
    @Binding var overlay: Overlay
    let canEditLines: Bool

    @ViewState private var isOpen = false

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            switch overlay.kind {
            case .grid:
                NumberRow(title: loc("Columns"), value: $overlay.columns, range: 1...40)
                NumberRow(title: loc("Rows"), value: $overlay.rows, range: 1...40)
            case .safeArea:
                SliderRow(title: loc("Margin"), value: $overlay.inset, range: 1...40, text: "\(Int(overlay.inset.rounded()))%")
            case .frame:
                Picker("Shape", selection: $overlay.ratio) {
                    ForEach(FrameRatio.usual.contains(overlay.ratio) ? FrameRatio.usual : FrameRatio.usual + [overlay.ratio], id: \.self) { Text($0.name).tag($0) }
                }
                RatioFields(ratio: $overlay.ratio)
            case .spiral, .triangles:
                Toggle("Flip across", isOn: $overlay.flipsAcross)
                Toggle("Flip down", isOn: $overlay.flipsDown)
            case .lines:
                Button(overlay.lines.isEmpty ? loc("Place Lines") : loc("Edit Lines"), action: settings.editLines).disabled(!canEditLines)
            default: EmptyView()
            }
            ColorPicker("Color", selection: Binding(get: { Color(hex: overlay.color) }, set: { overlay.color = $0.hex }), supportsOpacity: false).colorByKeys()
            SliderRow(title: loc("Opacity"), value: $overlay.opacity, range: 0.05...1, text: "\(Int((overlay.opacity * 100).rounded()))%")
            SliderRow(title: loc("Thickness"), value: $overlay.width, range: 0.5...8, text: "\(overlay.width.formatted(.number.precision(.fractionLength(1)))) pt")
            Toggle("Dashed", isOn: $overlay.isDashed)
            Button("Remove", role: .destructive) {
                let id = overlay.id
                settings.change(loc("Remove Grid Lines")) { $0.overlaySet.overlays.removeAll { $0.id == id } }
            }
        } label: {
            Toggle(overlay.title, isOn: $overlay.isOn)
        }
    }
}

/// Any shape can be typed, besides the usual ones.
private struct RatioFields: View {
    @Binding var ratio: FrameRatio

    var body: some View {
        LabeledContent("Own shape") {
            HStack(spacing: 4) {
                side(loc("Width"), $ratio.width)
                Text(":")
                side(loc("Height"), $ratio.height)
                Button("Rotate", systemImage: "rotate.right") { ratio = ratio.turned }.labelStyle(.iconOnly).help("Swap width and height")
            }
        }
    }

    private func side(_ title: String, _ value: Binding<Double>) -> some View {
        TextField(title, value: Binding(get: { value.wrappedValue }, set: { if $0 > 0, $0 < 10_000 { value.wrappedValue = $0 } }), format: .number.grouping(.never))
            .labelsHidden().multilineTextAlignment(.center).frame(width: 52)
    }
}

struct CropPicker: View {
    @ObservedObject var settings: ScreenSettings
    /// Shorter where a heading already says that this is the crop.
    var title = loc("Crop Preview")

    var body: some View {
        let now = settings.choices.overlaySet.crop.ratio
        Picker(title, systemImage: "crop", selection: Binding(get: { now }, set: settings.chooseCrop)) {
            Text("Full Picture").tag(FrameRatio?.none)
            ForEach(FrameRatio.usual, id: \.self) { Text($0.name).tag(FrameRatio?.some($0)) }
            if let now, !FrameRatio.usual.contains(now) { Text(now.name).tag(FrameRatio?.some(now)) }
        }
    }
}
