import CanonPTP
import LiveTools
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        TabView {
            tab("Layout", "rectangle.split.2x1") {
            Section("Layout") {
                    LazyVGrid(columns: [GridItem(spacing: 10), GridItem(spacing: 10)], spacing: 10) {
                        ForEach(PanelLayout.allCases, id: \.self, content: layoutButton)
                    }
                    Button("Reset panel sizes") { settings.choices.sizes = PanelSizes() }
                        .buttonStyle(WideButton())
                }
            }
            tab("Marking", "flag") { MarkSettings(settings: settings) }
            tab("Lightroom", "photo.stack") { Section("Lightroom Classic") { LightroomStatus(lightroom: model.lightroom) } }
            tab("Camera", "camera") {
            Section("Shutter count") {
                    switch model.state.shutterCount {
                    case .exact(let count):
                        LabeledContent("Shutter count", value: count.formatted())
                    case .upTo(let mechanical, let total):
                        LabeledContent("Mechanical shutter", value: range(mechanical))
                        if model.photoTotal == nil { LabeledContent("All photos", value: range(total)) }
                    case nil:
                        Text(model.isConnected ? "This camera has not given its shutter count." : "Connect a camera to see its shutter count.")
                            .foregroundStyle(.secondary)
                    }
                    if let total = model.photoTotal {
                        LabeledContent("All photos, at your last shot", value: total.formatted())
                    }
                    if model.canRequestShutterCount {
                        Button("Read shutter count", action: model.readShutterCount).buttonStyle(WideButton())
                    }
                }
                .monospacedDigit()
            }
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tab<Content: View>(_ name: String, _ symbol: String, @ViewBuilder _ content: () -> Content) -> some View {
        Form(content: content)
            .formStyle(.grouped)
            .tabItem { Label(name, systemImage: symbol) }
    }

    private func layoutButton(_ layout: PanelLayout) -> some View {
        let isOn = settings.choices.layout == layout
        return Button {
            // A strip's height makes no sense as a column's width, so sizes start afresh.
            if settings.choices.layout.controlsBelow != layout.controlsBelow { settings.choices.sizes = PanelSizes() }
            settings.choices.layout = layout
        } label: {
            HStack(spacing: 12) {
                LayoutPicture(layout: layout).frame(width: 84, height: 54)
                Text(layout.title).font(.system(size: 13)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Theme.ground, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? Theme.ink : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The camera rounds up to the next thousand, so the true number lies in a range.
    private func range(_ upper: UInt32) -> String {
        upper < 1000 ? upper.formatted() : "\((upper - 999).formatted()) to \(upper.formatted())"
    }
}

/// A small map of a layout: photos light, controls in the accent color.
private struct LayoutPicture: View {
    let layout: PanelLayout

    var body: some View {
        let photos = RoundedRectangle(cornerRadius: 2).fill(Theme.soft)
        let controls = RoundedRectangle(cornerRadius: 2).fill(Theme.accent)
        let view = RoundedRectangle(cornerRadius: 2).fill(Theme.key)
        switch layout {
        case .photosLeft:
            VStack(spacing: 4) { HStack(spacing: 4) { photos.frame(width: 12); view }; controls.frame(height: 16) }
        case .photosRight:
            VStack(spacing: 4) { HStack(spacing: 4) { view; photos.frame(width: 12) }; controls.frame(height: 16) }
        case .controlsLeft:
            HStack(spacing: 4) { controls.frame(width: 20); VStack(spacing: 4) { view; photos.frame(height: 12) } }
        case .controlsRight:
            HStack(spacing: 4) { VStack(spacing: 4) { view; photos.frame(height: 12) }; controls.frame(width: 20) }
        }
    }
}
