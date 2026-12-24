import AppKit
import LiveTools
import SwiftUI

/// The bar between a panel and the live view. Drag it to resize the panel,
/// double-click it to go back to the default size.
struct PanelEdge: View {
    @ObservedObject var settings: ScreenSettings
    let panel: PanelSizes.Panel
    /// The side of the panel that this bar is on.
    let edge: Edge

    @ViewState private var startSize: Double?
    @ViewState private var isHovered = false

    private var isFlat: Bool { edge == .top || edge == .bottom }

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
                        let layout = settings.choices.layout
                        let start = startSize ?? settings.choices.sizes.size(panel, in: layout)
                        startSize = start
                        set(start + growth(move.translation))
                    }
                    .onEnded { _ in startSize = nil }
            )
            .zIndex(1)
            .help("Drag to resize. Double-click to reset.")
            .accessibilityLabel(panel == .photos ? "Resize the photo strip" : "Resize the camera controls")
    }

    private func growth(_ move: CGSize) -> Double {
        switch edge {
        case .top: return -move.height
        case .bottom: return move.height
        case .leading: return -move.width
        case .trailing: return move.width
        }
    }

    private func set(_ size: Double?) {
        settings.choices.sizes.set(panel, to: size, in: settings.choices.layout)
    }
}
