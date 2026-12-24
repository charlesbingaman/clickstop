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
         tool("Tones", "H", "chart.bar.fill", \.showsHistogram),
         tool("Mono", "M", "circle.lefthalf.filled", \.tools.mono)]
    }

    var framingTools: [ShootingTool] {
        [tool("Peaking", "P", "scope", \.tools.peaking),
         tool("Last Photo", "O", "square.on.square", \.showsLastPhoto),
         tool("Mirror", "V", "arrow.left.and.right.righttriangle.left.righttriangle.right", \.isMirrored),
         tool("Grid", "G", "grid", \.showsGuides),
         tool("Focus Areas", "Y", "viewfinder.rectangular", \.showsFocus),
         tool("Autofocus", "U", "viewfinder", \.usesAutofocus)]
    }
}

extension ShootingModel {
    var zoomTool: ShootingTool {
        ShootingTool(name: "Zoom", key: "Z", symbol: "plus.magnifyingglass", isOn: isZoomed) { [weak self] in
            self?.toggleZoom()
        }
    }
}

/// The tools used most, always in reach of a finger.
struct ToolRail: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        VStack(spacing: 2) {
            ForEach([model.zoomTool, settings.framingTools[3], settings.exposureTools[0], settings.exposureTools[3]]) { tool in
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

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            group("Exposure", settings.exposureTools)
            group("Focus and Framing", [model.zoomTool] + settings.framingTools)
            Picker("Grid lines", selection: guides) {
                ForEach(GuideLines.presets, id: \.self) { Text($0.rawValue).tag(GuideLines?.some($0)) }
            }
            Picker("Crop preview", selection: $settings.choices.crop) {
                ForEach(CropPreview.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Button(settings.choices.lines.isEmpty ? "Place Your Own Lines" : "Edit Your Own Lines", systemImage: "line.diagonal",
                   action: settings.editLines)
                .disabled(!model.hasFrame)
                .help("Press L")
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
        .padding(20)
        .frame(width: 420)
    }

    /// Nothing is chosen while the grid is off or the lines are the user's own.
    private var guides: Binding<GuideLines?> {
        Binding(get: { settings.choices.showsGuides ? settings.choices.guides : nil }, set: { new in
            guard let new else { return }
            settings.choices.guides = new
            settings.choices.showsGuides = true
        })
    }

    private func group(_ name: String, _ tools: [ShootingTool]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.headline)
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
        }
    }
}
