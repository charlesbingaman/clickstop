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
    let toggle: () -> Void
    var id: KeyCommand { command }
}

extension ScreenSettings {
    private func tool(_ name: String, _ command: KeyCommand, _ symbol: String,
                      _ path: WritableKeyPath<ScreenChoices, Bool>) -> ShootingTool {
        ShootingTool(name: name, command: command, symbol: symbol, isOn: choices[keyPath: path]) { [weak self] in
            self?.choices[keyPath: path].toggle()
        }
    }

    var exposureTools: [ShootingTool] {
        [tool("False Color", .falseColor, "swatchpalette", \.tools.falseColor),
         tool("Highlights", .highlights, "square.lefthalf.filled", \.tools.highlights),
         tool("Shadows", .shadows, "square.righthalf.filled", \.tools.shadows),
         tool("Histogram", .histogram, "chart.bar.fill", \.showsHistogram),
         tool("Mono", .mono, "circle.lefthalf.filled", \.tools.mono)]
    }

    var framingTools: [ShootingTool] {
        [tool("Peaking", .peaking, "scope", \.tools.peaking),
         tool("Picture", .pictureOverlay, "square.on.square", \.showsLastPhoto),
         tool("Mirror", .mirror, "arrow.left.and.right.righttriangle.left.righttriangle.right", \.isMirrored),
         tool("Grid Lines", .overlays, "grid", \.showsGuides),
         tool("Focus Areas", .focusAreas, "viewfinder.rectangular", \.showsFocus),
         tool("Focus Before Shot", .focusBeforeShot, "camera.metering.center.weighted", \.usesAutofocus)]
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

/// The tools used most, always in reach of a finger. The histogram and the grid lines are second and third here and on an open photo.
struct ToolRail: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        VStack(spacing: 2) {
            button(model.zoomTool)
            button(settings.exposureTools[3]).tourSpot(.histogram)
            GridRailButton(settings: settings, isPhoto: false).tourSpot(.grid)
            button(settings.exposureTools[0])
            button(settings.exposureTools[4])
        }
        .padding(4)
        .floatingGlass(in: Capsule(), isInteractive: true)
    }

    private func button(_ tool: ShootingTool) -> some View {
        BarButton(name: tool.name, symbol: tool.symbol, command: tool.command, isOn: tool.isOn, action: tool.toggle)
    }
}

/// Turns the grid lines on and off, and below it is a way to another design.
struct GridRailButton: View {
    @ObservedObject var settings: ScreenSettings
    /// On a photo that has been taken, or on the live view.
    let isPhoto: Bool
    @ViewState private var isChoosing = false

    var body: some View {
        VStack(spacing: 0) {
            BarButton(name: "Grid Lines", symbol: "grid", command: .overlays, isOn: isPhoto ? settings.choices.cull.showsGuides : settings.choices.showsGuides) {
                if isPhoto { settings.choices.cull.showsGuides.toggle() } else { settings.choices.showsGuides.toggle() }
            }
            Button { isChoosing = true } label: {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).frame(width: 44, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tip("Choose other grid lines. The next design", .nextGrid)
            .accessibilityLabel("Choose other grid lines")
            .matchedPopover(isPresented: $isChoosing, arrowEdge: .leading) { GridPanel(settings: settings, isPhoto: isPhoto) { isChoosing = false } }
        }
        .contextMenu { GridItems(settings: settings, isPhoto: isPhoto) }
    }
}

/// Every design as a small picture. One click changes it.
private struct GridPanel: View {
    @ObservedObject var settings: ScreenSettings
    let isPhoto: Bool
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
                Button("Customize…") { settings.showsInspector = true; close() }.tip("Colors, thickness, sets and crops", .inspector)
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

/// Every assistant, with its key.
struct ToolTray: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let close: () -> Void
    @Environment(\.keys) private var keys

    var body: some View {
        Form {
            Section("Exposure") { grid(settings.exposureTools) }
            Section("Focus and Framing") { grid([model.zoomTool] + settings.framingTools + [model.depthTool].compactMap { $0 }) }
            Section("Live View") {
                Picker("Grid line set", selection: overlaySet) {
                    ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(Int?.some(index)) }
                }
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
        .formStyle(.grouped)
        .scrollIndicatorsFlash(onAppear: true)
        .atMost(height: 640)
        .frame(width: 460)
    }

    /// Nothing is chosen while grid lines are off.
    private var overlaySet: Binding<Int?> {
        Binding(get: { settings.choices.showsGuides ? settings.choices.overlayIndex : nil }, set: { new in
            guard let new else { return }
            settings.choices.overlayIndex = new
            settings.choices.showsGuides = true
        })
    }

    private func grid(_ tools: [ShootingTool]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
            ForEach(tools) { tool in
                Toggle(isOn: Binding(get: { tool.isOn }, set: { _ in tool.toggle() })) {
                    HStack(spacing: 8) {
                        Image(systemName: tool.symbol).frame(width: 22)
                        Text(tool.name).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(keys.shortcut(for: tool.command, in: .live)?.title ?? "").opacity(0.6).accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 26)
                }
                .toggleStyle(.button)
            }
        }
        .controlSize(.large)
    }
}
