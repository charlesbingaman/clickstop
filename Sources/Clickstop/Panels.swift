import LiveTools
import SwiftUI

/// The photos and the controls around the live view or a large photo, with a bar beside each to resize it. Every page with a large
/// picture is made of this, so that they are arranged alike.
struct Panels<Picture: View, Photos: View, Controls: View>: View {
    @ObservedObject var settings: ScreenSettings
    /// As the panels are now, which is not the chosen layout while the picture is upright.
    let layout: PanelLayout
    /// Off while the column beside a photo is closed.
    var hasControls = true
    @ViewBuilder let picture: () -> Picture
    @ViewBuilder let photos: () -> Photos
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        PanelStack(layout: layout, sizes: settings.choices.sizes, hasControls: hasControls) {
            picture()
            fading(photos(), with: layout.photos == .bottom)
            PanelEdge(settings: settings, panel: .photos, layout: layout)
            if hasControls {
                fading(controls(), with: layout.controls == .bottom)
                PanelEdge(settings: settings, panel: .controls, layout: layout)
            }
        }
    }

    /// A panel that goes from below the picture to its side fades from one place to the other. The picture has its new place at once.
    private func fading(_ panel: some View, with isBelow: Bool) -> some View {
        panel.id(isBelow).transition(.opacity).animation(.easeOut(duration: 0.2), value: isBelow)
    }
}

/// The picture comes first, then the photos and the controls, each with its bar. The picture stays the same view in every layout,
/// so the live view goes on without a break when the camera is turned.
private struct PanelStack: Layout {
    let layout: PanelLayout
    let sizes: PanelSizes
    let hasControls: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 1100, height: 700))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = PanelFrames(layout, sizes, hasControls: hasControls, in: bounds, gap: Theme.gap)
        for (view, frame) in zip(subviews, [frames.picture, frames.photos, frames.photosEdge, frames.controls, frames.controlsEdge]) {
            view.place(at: frame.origin, proposal: ProposedViewSize(frame.size))
        }
    }
}
