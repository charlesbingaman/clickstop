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
        [tool("False color", "F", "swatchpalette", \.tools.falseColor),
         tool("Highlights", "E", "square.lefthalf.filled", \.tools.highlights),
         tool("Tones", "H", "chart.bar.fill", \.showsHistogram),
         tool("Mono", "M", "circle.lefthalf.filled", \.tools.mono)]
    }

    var framingTools: [ShootingTool] {
        [tool("Peaking", "P", "scope", \.tools.peaking),
         tool("Last photo", "O", "square.on.square", \.showsLastPhoto),
         tool("Mirror", "V", "arrow.left.and.right.righttriangle.left.righttriangle.right", \.isMirrored),
         tool("Grid", "G", "grid", \.showsGuides),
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

private struct ToolButton: View {
    let tool: ShootingTool
    let showsKey: Bool
    var rest = Theme.raised
    var height: CGFloat = 74

    var body: some View {
        Button(action: tool.toggle) {
            VStack(spacing: 6) {
                Image(systemName: tool.symbol).font(.system(size: 19)).frame(height: 24)
                HStack(spacing: 4) {
                    Text(tool.name)
                    if showsKey { Text(tool.key).opacity(0.7) }
                }
                .font(Theme.text(13))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .foregroundStyle(tool.isOn ? Theme.ground : Theme.ink)
            .background(tool.isOn ? Theme.ink : rest, in: RoundedRectangle(cornerRadius: Theme.control))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tool.isOn ? .isSelected : [])
    }
}

/// The tools used most, always in reach.
struct ToolRail: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @Binding var showsTools: Bool

    var body: some View {
        let more = ShootingTool(name: "More", key: "T", symbol: "slider.horizontal.3", isOn: showsTools) {
            showsTools.toggle()
        }
        let tools = [model.zoomTool, settings.framingTools[3], settings.exposureTools[0], settings.exposureTools[3], more]
        // Lower buttons when the panel below is dragged high and the picture gets short.
        ViewThatFits(in: .vertical) {
            ForEach([74, 58] as [CGFloat], id: \.self) { height in
                VStack(spacing: 6) {
                    ForEach(tools) { ToolButton(tool: $0, showsKey: false, rest: .clear, height: height) }
                }
            }
        }
        .frame(width: 76)
        .padding(6)
        .background(Theme.glass, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
    }
}

/// Every assistant, with its key.
struct ToolTray: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView(showsIndicators: false) { content }
        }
        .frame(width: 384)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 12)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            group("Exposure", settings.exposureTools)
            group("Focus and framing", [model.zoomTool] + settings.framingTools)
            row("Lines") {
                ForEach(GuideLines.presets, id: \.self) { lines in
                    segment(lines.rawValue, isOn: settings.choices.showsGuides && settings.choices.guides == lines) {
                        settings.choices.guides = lines
                        settings.choices.showsGuides = true
                    }
                }
            }
            Button(action: settings.editLines) {
                HStack {
                    Text(settings.choices.lines.isEmpty ? "Place your own lines" : "Edit your own lines")
                    Spacer()
                    KeyCap(key: "L")
                }
            }
            .buttonStyle(WideButton())
            row("Crop") {
                ForEach(CropPreview.allCases, id: \.self) { crop in
                    segment(crop.rawValue, isOn: settings.choices.crop == crop) { settings.choices.crop = crop }
                }
            }
        }
        .padding(16)
    }

    private func group(_ name: String, _ tools: [ShootingTool]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(Theme.text(15)).foregroundStyle(Theme.soft)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(tools) { ToolButton(tool: $0, showsKey: true) }
            }
        }
    }

    private func row<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(name).font(Theme.text(15)).foregroundStyle(Theme.soft).frame(width: 44, alignment: .leading)
            HStack(spacing: 4) { content() }
                .padding(4)
                .background(Theme.ground, in: RoundedRectangle(cornerRadius: Theme.control))
        }
    }

    private func segment(_ name: String, isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name)
                .font(Theme.text(14))
                .foregroundStyle(isOn ? Theme.ink : Theme.soft)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isOn ? Theme.key : .clear, in: RoundedRectangle(cornerRadius: Theme.control))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
