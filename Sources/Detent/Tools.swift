import LiveTools
import SwiftUI

/// One assistant: its name, its key, and what it switches.
struct ShootingTool: Identifiable {
    let name: String
    let key: String
    let symbol: String
    let isOn: Bool
    let toggle: () -> Void
    var id: String { key }
}

extension ScreenSettings {
    private func tool(_ name: String, _ key: String, _ symbol: String,
                      _ path: WritableKeyPath<ScreenChoices, Bool>) -> ShootingTool {
        ShootingTool(name: name, key: key, symbol: symbol, isOn: choices[keyPath: path]) { [weak self] in
            self?.choices[keyPath: path].toggle()
        }
    }

    var exposureTools: [ShootingTool] {
        [tool("False Color", "F", "swatchpalette", \.tools.falseColor),
         tool("Highlights", "E", "square.lefthalf.filled", \.tools.highlights),
         tool("Shadows", "J", "square.righthalf.filled", \.tools.shadows),
         tool("Tones", "H", "chart.bar.fill", \.showsHistogram),
         tool("Mono", "M", "circle.lefthalf.filled", \.tools.mono)]
    }

    var framingTools: [ShootingTool] {
        [tool("Peaking", "P", "scope", \.tools.peaking),
         tool("Picture", "O", "square.on.square", \.showsLastPhoto),
         tool("Mirror", "V", "arrow.left.and.right.righttriangle.left.righttriangle.right", \.isMirrored),
         tool("Overlays", "G", "grid", \.showsGuides),
         tool("Focus Areas", "Y", "viewfinder.rectangular", \.showsFocus),
         tool("Focus Before Shot", "U", "camera.metering.center.weighted", \.usesAutofocus)]
    }
}

extension ShootingModel {
    var zoomTool: ShootingTool {
        ShootingTool(name: isZoomed ? "Zoom \(Int(zoomFactor))×" : "Zoom", key: "Z", symbol: nextZoom == nil ? "minus.magnifyingglass" : "plus.magnifyingglass",
                     isOn: isZoomed) { [weak self] in self?.toggleZoom() }
    }

    /// Nil when the camera cannot do it from the computer.
    var depthTool: ShootingTool? {
        guard camera.abilities.contains(.depthPreview) else { return nil }
        return ShootingTool(name: "Depth of Field", key: "/", symbol: "camera.aperture", isOn: showsDepth) { [weak self] in self?.toggleDepth() }
    }
}

/// The tools used most, always in reach of a finger.
struct ToolRail: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        VStack(spacing: 2) {
            ForEach([model.zoomTool, settings.framingTools[3], settings.exposureTools[0], settings.exposureTools[4]]) { tool in
                Button(action: tool.toggle) {
                    Image(systemName: tool.symbol)
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(tool.isOn ? Theme.ground : Theme.ink)
                        .background(tool.isOn ? Theme.ink : .clear, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("\(tool.name) (\(tool.key))")
                .accessibilityLabel(tool.name)
                .accessibilityAddTraits(tool.isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .floatingGlass(in: Capsule(), isInteractive: true)
    }
}

/// Every assistant, with its key.
struct ToolTray: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let close: () -> Void

    var body: some View {
        Form {
            Section("Exposure") { grid(settings.exposureTools) }
            Section("Focus and Framing") { grid([model.zoomTool] + settings.framingTools + [model.depthTool].compactMap { $0 }) }
            Section("Live View") {
                Picker("Overlay set", selection: overlaySet) {
                    ForEach(Array(settings.choices.overlaySets.enumerated()), id: \.element.id) { index, set in Text(set.name).tag(Int?.some(index)) }
                }
                CropPicker(settings: settings, title: "Crop preview").labelStyle(.titleOnly)
                Picker("Turned", selection: $settings.choices.turn) { ForEach(LiveTurn.allCases, id: \.self) { Text($0.name).tag($0) } }
                    .help("For a camera that is held upright or hangs over a table (Command-L, Command-R)")
                HStack {
                    Button(settings.choices.lines.isEmpty ? "Place Your Own Lines" : "Edit Your Own Lines", systemImage: "line.diagonal",
                           action: settings.editLines)
                        .disabled(!model.hasFrame)
                        .help("Press L")
                    Spacer()
                    Button("Customize…") { settings.showsInspector = true; close() }
                        .help("Colors, grids, crops, pictures and limits (Command-Option-I)")
                }
            }
            Section { NightRows(night: settings.night) }
        }
        .formStyle(.grouped)
        .scrollIndicatorsFlash(onAppear: true)
        .atMost(height: 640)
        .frame(width: 460)
    }

    /// Nothing is chosen while overlays are off.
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
                        Text(tool.key).opacity(0.6).accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 26)
                }
                .toggleStyle(.button)
            }
        }
        .controlSize(.large)
    }
}
