import AppKit
import LiveTools
import SwiftUI
import Words

/// The bar between a panel and the picture. Drag it to resize the panel,
/// double-click it to go back to the default size.
struct PanelEdge: View {
    @ObservedObject var settings: ScreenSettings
    let panel: PanelSizes.Panel
    /// As the panels are now, which is not the chosen layout while the picture is upright.
    let layout: PanelLayout

    @ViewState private var startSize: Double?
    @ViewState private var isHovered = false

    /// The side of the window that the panel is on.
    private var side: PanelLayout.Side { panel == .photos ? layout.photos : layout.controls }
    private var isFlat: Bool { side == .bottom }

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.notch)
            .fill(startSize != nil || isHovered ? Theme.ink : Theme.line)
            .frame(width: isFlat ? 56 : 5, height: isFlat ? 5 : 56)
            .frame(maxWidth: isFlat ? .infinity : Theme.gap, maxHeight: isFlat ? Theme.gap : .infinity)
            // Reaches past the gap on both sides, so a finger can catch it.
            .contentShape(Rectangle().inset(by: -8))
            .onHover { inside in
                isHovered = inside
                if inside { (isFlat ? NSCursor.resizeUpDown : .resizeLeftRight).push() } else { NSCursor.pop() }
            }
            .onTapGesture(count: 2) { set(nil) }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { move in
                        let start = startSize ?? settings.choices.sizes.size(panel, in: layout)
                        startSize = start
                        set(start + growth(move.translation))
                    }
                    .onEnded { _ in startSize = nil }
            )
            .zIndex(1)
            .help("Drag to resize. Double-click to reset.")
            .accessibilityLabel(panel == .photos ? loc("Resize the filmstrip") : loc("Resize the column of controls"))
    }

    private func growth(_ move: CGSize) -> Double {
        switch side {
        case .left: move.width
        case .right: -move.width
        case .bottom: -move.height
        }
    }

    private func set(_ size: Double?) {
        settings.choices.sizes.set(panel, to: size, in: layout)
    }
}
