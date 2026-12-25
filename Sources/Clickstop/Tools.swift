import AppKit
import LiveTools
import Shortcuts
import SwiftUI

/// One assistant: its name, the command for its key, and what it switches.
struct ShootingTool: Identifiable {
    let name: String
    let command: KeyCommand
    let symbol: String
    let isOn: Bool
    var isAvailable = true
    let toggle: () -> Void
    var id: KeyCommand { command }
}

/// The symbols of what helps with a picture. Each is the same in every view and menu, so that it is found at a glance.
enum ToolSymbol {
    static let histogram = "chart.bar.fill", grid = "grid", info = "info.circle", assistants = "slider.horizontal.3"
    /// Where the camera focuses, or did. Without the point it is `autofocus`, which makes the camera focus.
    static let focusPoint = "dot.viewfinder", autofocus = "viewfinder"
}

extension ScreenSettings {
    private func tool(_ name: String, _ command: KeyCommand, _ symbol: String,
                      _ path: WritableKeyPath<ScreenChoices, Bool>) -> ShootingTool {
        ShootingTool(name: name, command: command, symbol: symbol, isOn: choices[keyPath: path]) { [weak self] in
            self?.choices[keyPath: path].toggle()
        }
    }

    // The live view and photos remember on their own what is shown.
    func histogramTool(isPhoto: Bool) -> ShootingTool { tool("Histogram", .histogram, ToolSymbol.histogram, isPhoto ? \.cull.showsTones : \.showsHistogram) }
    func gridTool(isPhoto: Bool) -> ShootingTool { tool("Grid Lines", .overlays, ToolSymbol.grid, isPhoto ? \.cull.showsGuides : \.showsGuides) }
    func infoTool(isPhoto: Bool) -> ShootingTool { tool("Info", .photoInfo, ToolSymbol.info, isPhoto ? \.cull.showsDetails : \.showsExposure) }
    func focusTool(isPhoto: Bool) -> ShootingTool { tool("Focus Points", .focusAreas, ToolSymbol.focusPoint, isPhoto ? \.cull.showsFocusPoints : \.showsFocus) }
    var falseColorTool: ShootingTool { tool("False Color", .falseColor, "swatchpalette", \.tools.falseColor) }
    var monoTool: ShootingTool { tool("Mono", .mono, "circle.lefthalf.filled", \.tools.mono) }
    var closeUpsTool: ShootingTool { tool("Close-Ups", .closeUps, "person.crop.square", \.cull.showsCloseUps) }

    var exposureTools: [ShootingTool] {
        [histogramTool(isPhoto: false), infoTool(isPhoto: false), falseColorTool,
         tool("Highlights", .highlights, "square.lefthalf.filled", \.tools.highlights),
         tool("Shadows", .shadows, "square.righthalf.filled", \.tools.shadows),
         monoTool]
    }

    var framingTools: [ShootingTool] {
        [gridTool(isPhoto: false),
         focusTool(isPhoto: false),
         tool("Peaking", .peaking, "scope", \.tools.peaking),
         tool("Picture", .pictureOverlay, "square.on.square", \.showsLastPhoto),
         tool("Mirror", .mirror, "arrow.left.and.right.righttriangle.left.righttriangle.right", \.isMirrored),
         tool("Focus Before Shot", .focusBeforeShot, ToolSymbol.autofocus, \.usesAutofocus)]
    }

    /// The same for photos that have been taken.
    var photoExposureTools: [ShootingTool] {
        [histogramTool(isPhoto: true), infoTool(isPhoto: true),
         tool("Highlights", .highlights, "square.lefthalf.filled", \.cull.showsHighlights),
         tool("Shadows", .shadows, "square.righthalf.filled", \.cull.showsShadows)]
    }

    var photoFramingTools: [ShootingTool] {
        [gridTool(isPhoto: true), focusTool(isPhoto: true)]
    }
}

extension ShootingModel {
    var zoomTool: ShootingTool {
        ShootingTool(name: isZoomed ? "Zoom \(Int(zoomFactor))×" : "Zoom", command: .zoom, symbol: nextZoom == nil ? "minus.magnifyingglass" : "plus.magnifyingglass",
                     isOn: isZoomed) { [weak self] in self?.toggleZoom() }
    }

    /// Nil when the camera cannot do it from the computer.
    var depthTool: ShootingTool? {
        guard camera.abilities.contains(.depthPreview) else { return nil }
        return ShootingTool(name: "Depth of Field", command: .depth, symbol: "camera.aperture", isOn: showsDepth) { [weak self] in self?.toggleDepth() }
    }
}

extension ShootingModel {
    /// None without a power zoom lens on a camera that can be told to use it.
    var lensTools: [ShootingTool] {
        guard canZoomLens else { return [] }
        return [ShootingTool(name: "Zoom Lens Closer", command: .lensCloser, symbol: "arrow.up.left.and.arrow.down.right", isOn: false) { [weak self] in self?.zoomLens(.closer) },
                ShootingTool(name: "Zoom Lens Wider", command: .lensWider, symbol: "arrow.down.right.and.arrow.up.left", isOn: false) { [weak self] in self?.zoomLens(.wider) }]
    }
}

/// Every design as a small picture. One click changes it.
struct GridPanel: View {
    @ObservedObject var settings: ScreenSettings
    let isPhoto: Bool
    /// The inspector for lines is beside the live view.
    let canCustomize: Bool
    let close: () -> Void

    var body: some View {
        let isOn = isPhoto ? settings.choices.cull.showsGuides : settings.choices.showsGuides
        VStack(alignment: .leading, spacing: 14) {
            Text("Grid Lines").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(108), spacing: 10), count: 3), spacing: 12) {
                ForEach(Overlay.Kind.allCases, id: \.self) { kind in design(kind, isOn && settings.choices.overlaySet.shown.contains(kind)) }
            }
            if settings.choices.overlaySets.count > 1 {
                Picker("Set", selection: $settings.choices.overlayIndex) {
                    ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(index) }
                }
                .fixedSize()
            }
            HStack {
                Text("Shift-click shows several at once.").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if canCustomize { Button("Customize…") { settings.showsInspector = true; close() }.tip("Colors, thickness, sets and crops", .inspector) }
            }
        }
        .padding(16)
        .frame(width: 376)
    }

    private func design(_ kind: Overlay.Kind, _ isShown: Bool) -> some View {
        // Lines of one's own are placed on the live view.
        let isEmpty = kind == .lines && settings.choices.lines.isEmpty
        return Button {
            settings.showGrid(kind, adds: NSEvent.modifierFlags.contains(.shift), isPhoto: isPhoto)
            if isEmpty { close() }
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    Theme.photoGround
                    if isEmpty { Image(systemName: "plus").font(.system(size: 17)) } else { OverlayDrawing(overlays: [sample(kind)]) }
                }
                .frame(width: 108, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: Theme.control))
                .overlay { if isShown { RoundedRectangle(cornerRadius: Theme.control).strokeBorder(.tint, lineWidth: 3) } }
                Text(kind.rawValue).font(Theme.text(12, isShown ? .semibold : .regular)).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dimmed(isEmpty && isPhoto)
        .accessibilityLabel(kind.rawValue)
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    /// In the colors it has in this set.
    private func sample(_ kind: Overlay.Kind) -> Overlay {
        var sample = settings.choices.overlaySet.overlays.first { $0.kind == kind } ?? Overlay(kind)
        (sample.isOn, sample.opacity) = (true, 1)
        return sample
    }
}

/// The same as a menu.
struct GridItems: View {
    @ObservedObject var settings: ScreenSettings
    let isPhoto: Bool

    var body: some View {
        let isOn = isPhoto ? settings.choices.cull.showsGuides : settings.choices.showsGuides
        let shown = settings.choices.overlaySet.shown
        ForEach(Overlay.Kind.allCases, id: \.self) { kind in
            Toggle(kind.rawValue, isOn: Binding(get: { isOn && shown.contains(kind) }, set: { _ in settings.showGrid(kind, isPhoto: isPhoto) }))
                .disabled(isPhoto && kind == .lines && settings.choices.lines.isEmpty)
        }
    }
}

/// Every assistant of the live view, with its key.
struct ToolTray: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let close: () -> Void
    @Environment(\.keys) private var keys

    var body: some View {
        Form {
            Section("Exposure") { ToolGrid(tools: settings.exposureTools, place: .live) }
            Section("Focus and Framing") { ToolGrid(tools: [model.zoomTool] + settings.framingTools + [model.depthTool].compactMap { $0 }, place: .live) }
            Section("Live View") {
                GridSetPicker(settings: settings, isPhoto: false)
                CropPicker(settings: settings, title: "Crop preview").labelStyle(.titleOnly)
                Picker("Rotated", selection: Binding(get: { model.followsCamera ? nil : model.turn }, set: { settings.rotate(model, to: $0) })) {
                    Text("With the Camera").tag(LiveTurn?.none)
                    Divider()
                    ForEach(LiveTurn.allCases, id: \.self) { Text($0.name).tag(LiveTurn?.some($0)) }
                }
                .help("Upright by itself when the camera is held vertically, or always the same (left \(keys.shortcut(for: .rotateLeft)?.title ?? "in the View menu"), right \(keys.shortcut(for: .rotateRight)?.title ?? "in the View menu"))")
                HStack {
                    Button(settings.choices.lines.isEmpty ? "Place Your Own Lines" : "Edit Your Own Lines", systemImage: "line.diagonal",
                           action: settings.editLines)
                        .disabled(!model.hasFrame)
                        .tip("Lines at any place and angle", .ownLines)
                    Spacer()
                    Button("Customize…") { settings.showsInspector = true; close() }
                        .tip("Colors, grids, crops, pictures and limits", .inspector)
                }
            }
            Section { NightRows(night: settings.night) }
        }
        .modifier(TrayForm())
    }
}

/// The same for a photo that has been taken.
struct PhotoTray: View {
    @ObservedObject var settings: ScreenSettings
    let desk: PhotoDesk
    let place: KeyPlace
    let zoom: ShootingTool
    /// What only this photo can do.
    let extras: [ShootingTool]

    var body: some View {
        Form {
            Section("Exposure") { ToolGrid(tools: settings.photoExposureTools, place: place) }
            Section("Focus and Framing") { ToolGrid(tools: [zoom] + settings.photoFramingTools + extras, place: place) }
            Section("Photo") {
                Picker("Histogram view", selection: $settings.choices.scopes.kind) { ForEach(ScopeKind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                GridSetPicker(settings: settings, isPhoto: true)
                CropPicker(settings: settings, title: "Crop preview").labelStyle(.titleOnly).disabled(!settings.choices.cull.showsGuides)
                LabeledContent("Rotate") {
                    HStack {
                        Button("Rotate Left", systemImage: "rotate.left") { desk.turn(by: -90) }.tip("Rotate left", .rotateLeft)
                        Button("Rotate Right", systemImage: "rotate.right") { desk.turn(by: 90) }.tip("Rotate right", .rotateRight)
                    }
                    .labelStyle(.iconOnly)
                }
                // A photo on a card has to be imported first.
                .disabled(desk.isOnCard)
            }
        }
        .modifier(TrayForm())
    }
}

private struct TrayForm: ViewModifier {
    func body(content: Content) -> some View {
        content.formStyle(.grouped).scrollIndicatorsFlash(onAppear: true).atMost(height: 640).frame(width: 460)
    }
}

/// Which set of grid lines is shown, or that they are off. Choosing one shows it.
struct GridSetPicker: View {
    @ObservedObject var settings: ScreenSettings
    let isPhoto: Bool
    var title = "Grid line set"

    var body: some View {
        let path: WritableKeyPath<ScreenChoices, Bool> = isPhoto ? \.cull.showsGuides : \.showsGuides
        let chosen = Binding<Int?>(get: { settings.choices[keyPath: path] ? settings.choices.overlayIndex : nil }, set: { new in
            if let new { settings.choices.overlayIndex = new }
            settings.choices[keyPath: path] = new != nil
        })
        Picker(title, selection: chosen) {
            Text("Off").tag(Int?.none)
            ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(Int?.some(index)) }
        }
    }
}

/// Assistants with their names and keys, two in a row.
private struct ToolGrid: View {
    let tools: [ShootingTool]
    let place: KeyPlace
    @Environment(\.keys) private var keys

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
            ForEach(tools) { tool in
                Toggle(isOn: Binding(get: { tool.isOn }, set: { _ in tool.toggle() })) {
                    HStack(spacing: 8) {
                        Image(systemName: tool.symbol).frame(width: 22)
                        Text(tool.name).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(keys.shortcut(for: tool.command, in: place)?.title ?? "").opacity(0.6).accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 26)
                }
                .toggleStyle(.button)
                .disabled(!tool.isAvailable)
            }
        }
        .controlSize(.large)
    }
}
