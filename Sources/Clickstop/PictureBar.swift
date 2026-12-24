import LiveTools
import Shortcuts
import SwiftUI

/// How much of a view the bar takes.
enum BarSize {
    static let width: CGFloat = 52, margin: CGFloat = 16
    /// What a photo leaves free at the right, so that the bar stands beside it and not on it.
    static let isInTitle = ProcessInfo.processInfo.arguments.contains("--title-bar")
    static let room: CGFloat = isInTitle ? 0 : width + margin + 8
    static let clear = ClearRoom(right: room)
    private static let button: CGFloat = 44, gap: CGFloat = 2

    /// With zoom, histogram, grid lines and their arrow, info, a line and the last button, and so many between these two.
    static func height(extras: Int) -> CGFloat { 5 * button + 24 + 9 + 5 * gap + 8 + CGFloat(extras) * (button + gap) }
}

/// The buttons at the top right of every large picture: the live view, a photo beside it, and each photo while culling.
/// Zoom, histogram, grid lines and info come first and all assistants last, so each is always at the same place.
struct PictureBar<Panel: View>: View {
    @ObservedObject var settings: ScreenSettings
    let place: KeyPlace
    let zoom: ShootingTool
    /// What is used often here and nowhere else.
    let extras: [ShootingTool]
    /// What the last button opens.
    @ViewBuilder let panel: () -> Panel

    var body: some View {
        if !BarSize.isInTitle { GeometryReader { space in
            // In a very low window the extra ones are only behind the last button.
            buttons(space.size.height >= BarSize.height(extras: extras.count) ? extras : [])
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .padding(BarSize.margin)
        .onDisappear { settings.showsAssistants = false } }
    }

    private func buttons(_ extras: [ShootingTool]) -> some View {
        VStack(spacing: 2) {
            button(zoom)
            button(settings.histogramTool(isPhoto: place != .live)).tourSpot(.histogram)
            GridBarButton(settings: settings, place: place).tourSpot(.grid)
            button(settings.infoTool(isPhoto: place != .live))
            Divider().frame(width: 28).padding(.vertical, 4)
            ForEach(extras) { button($0) }
            BarButton(name: "All Assistants", symbol: ToolSymbol.assistants, command: .assistants, place: place, isOn: settings.showsAssistants) {
                settings.showsAssistants.toggle()
            }
            .matchedPopover(isPresented: $settings.showsAssistants, arrowEdge: .leading, content: panel)
        }
        .padding(4)
        .floatingGlass(in: Capsule(), isInteractive: true)
    }

    private func button(_ tool: ShootingTool) -> some View {
        BarButton(name: tool.name, symbol: tool.symbol, command: tool.command, place: place, isOn: tool.isOn, action: tool.toggle).dimmed(!tool.isAvailable)
    }
}

struct TitleTool: View {
    let tool: ShootingTool
    var body: some View { Toggle(isOn: Binding(get: { tool.isOn }, set: { _ in tool.toggle() })) { Label(tool.name, systemImage: tool.symbol) }.toggleStyle(.button).help(tool.name) }
}

struct TitleAssistants<Panel: View>: View {
    @ObservedObject var settings: ScreenSettings
    @ViewBuilder let panel: () -> Panel
    var body: some View {
        Button("All Assistants", systemImage: ToolSymbol.assistants) { settings.showsAssistants.toggle() }
            .matchedPopover(isPresented: $settings.showsAssistants, arrowEdge: .bottom, content: panel)
    }
}

/// On the live view.
struct LiveBar: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        PictureBar(settings: settings, place: .live, zoom: model.zoomTool, extras: [settings.falseColorTool, settings.monoTool]) {
            ToolTray(model: model, settings: settings) { settings.showsAssistants = false }
        }
    }
}

/// Beside a photo that has been taken.
struct PhotoBar: View {
    @ObservedObject var settings: ScreenSettings
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var zoom: ZoomState
    let place: KeyPlace
    let hasCloseUps: Bool

    var body: some View {
        let zoomTool = ShootingTool(name: zoom.isZoomed ? "Show the Whole Photo" : "Zoom to 100%", command: .zoom,
                                    symbol: zoom.isZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass", isOn: zoom.isZoomed) { [desk] in desk.toggleZoom() }
        // A photo on a card has no place yet where a drawing could be kept.
        let draw = desk.isOnCard ? nil : ShootingTool(name: "Draw", command: .draw, symbol: "pencil.tip.crop.circle", isOn: desk.isDrawing,
                                                      isAvailable: !desk.isComparing) { [desk] in desk.toggleDrawing() }
        let extras = [draw, hasCloseUps ? settings.closeUpsTool : nil].compactMap { $0 }
        PictureBar(settings: settings, place: place, zoom: zoomTool, extras: extras) {
            PhotoTray(settings: settings, desk: desk, place: place, zoom: zoomTool, extras: extras)
        }
    }
}

/// Turns the grid lines on and off, and below it is a way to another design.
private struct GridBarButton: View {
    @ObservedObject var settings: ScreenSettings
    let place: KeyPlace
    @ViewState private var isChoosing = false
    @Environment(\.keys) private var keys

    var body: some View {
        let isPhoto = place != .live, tool = settings.gridTool(isPhoto: isPhoto)
        VStack(spacing: 0) {
            BarButton(name: tool.name, symbol: tool.symbol, command: tool.command, place: place, isOn: tool.isOn, action: tool.toggle)
            Button { isChoosing = true } label: {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).frame(width: 44, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Choose other grid lines" + (keys.shortcut(for: .nextGrid, in: place).map { ". The next design (\($0.title))" } ?? ""))
            .accessibilityLabel("Choose other grid lines")
            .matchedPopover(isPresented: $isChoosing, arrowEdge: .leading) {
                GridPanel(settings: settings, isPhoto: isPhoto, canCustomize: place == .live || place == .photo) { isChoosing = false }
            }
        }
        .contextMenu { GridItems(settings: settings, isPhoto: isPhoto) }
    }
}
