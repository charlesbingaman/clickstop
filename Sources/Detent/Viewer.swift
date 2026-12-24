import LiveTools
import SwiftUI

/// The live view, or a photo being looked at, with the chosen assistants on top.
struct Viewer: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    @ObservedObject private var focus: FocusControl
    @ObservedObject private var neutral: NeutralPicker
    @ObservedObject private var client: ClientReview

    @ViewState private var isDropping = false

    init(model: ShootingModel, settings: ScreenSettings) {
        self.model = model
        self.settings = settings
        focus = model.focus
        neutral = model.neutral
        client = model.client
    }

    private var choices: ScreenChoices { settings.choices }

    var body: some View {
        ZStack {
            // Photos sit on a neutral gray, so that nothing colored touches them.
            if model.hasFrame || model.reviewed != nil { Theme.photoGround } else { Theme.panel }
            picture
            if isDropping { dropMark }
            if model.isShooting { Color.black.opacity(0.35).allowsHitTesting(false) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelCorner))
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            do { try settings.overlay(url) } catch { model.report("The picture could not be used. \(error.localizedDescription)") }
            return true
        } isTargeted: { isDropping = $0 }
        .overlay(alignment: choices.histogramCorner.alignment) {
            if !settings.isEditingLines, !focus.isOpen, model.reviewed == nil { Readouts(live: model.live, choices: choices).padding(16) }
        }
        .overlay(alignment: .bottom) {
            if settings.isEditingLines, !model.isZoomed {
                GuideBar(settings: settings).padding(16)
            } else if focus.isOpen, model.hasFrame, model.reviewed == nil {
                FocusBar(model: model, focus: focus).padding(16)
            }
        }
        .overlay(alignment: .topTrailing) {
            if model.isConnected, !settings.isEditingLines, model.reviewed == nil {
                ToolRail(model: model, settings: settings).padding(16)
            }
        }
        .overlay {
            if let photo = model.reviewed, let set = model.markSet {
                MarkOverlay(model: model, marks: model.marks, photo: photo, set: settings.choices.markSets[set])
            }
        }
        .overlay(alignment: .bottom) {
            if let photo = model.reviewed, let place = model.photos.firstIndex(where: { $0.id == photo.id }) {
                Text("\(photo.name), \(place + 1) of \(model.photos.count)")
                    .font(Theme.text(13)).monospacedDigit().lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 14).frame(height: 32)
                    .background(.regularMaterial, in: Capsule())
                    .padding(16)
                    // Leaves the corners to the marking buttons.
                    .padding(.horizontal, model.markSet == nil ? 0 : 190)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 10) {
                if model.reviewed != nil {
                    Button(action: model.closeReview) {
                        Label("Back to Live View", systemImage: "camera.viewfinder")
                            .font(Theme.text(13, .medium))
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .contentShape(Capsule())
                            .floatingGlass(in: Capsule(), isInteractive: true)
                    }
                    .buttonStyle(.plain)
                }
                if let problem = model.problem { notice(problem) }
                if neutral.isPicking || neutral.isWorking { neutralHint }
            }
            .padding(16)
        }
    }

    @ViewBuilder private var dropMark: some View {
        RoundedRectangle(cornerRadius: Theme.panelCorner).strokeBorder(.tint, lineWidth: 4).allowsHitTesting(false)
    }

    private var neutralHint: some View {
        HStack(spacing: 12) {
            if neutral.isWorking { ProgressView().controlSize(.small) } else { Image(systemName: "eyedropper") }
            Text(neutral.isWorking ? "Setting the color temperature" : "Tap something gray or white in the picture")
            if neutral.isPicking { Button("Cancel") { neutral.isPicking = false }.buttonStyle(.borderless) }
        }
        .font(Theme.text(13))
        .padding(.horizontal, 16).frame(height: 44)
        .floatingGlass(in: Capsule())
    }

    /// Something went wrong that needs no answer, so it does not stop the work as an alert would.
    private func notice(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.alert)
                Text(problem).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Button("Close", systemImage: "xmark", action: model.dismissProblem)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            if model.canSkipFocus {
                Button("Take It Without Focusing") { model.takePhoto(autofocus: false) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(Theme.text(13))
        .padding(16)
        .frame(width: 440)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var picture: some View {
        if model.reviewed != nil {
            if let image = model.reviewImage {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .overlay { if let photo = model.reviewed { ClientPins(notes: client[photo].notes) } }
            } else {
                ProgressView()
            }
        } else if model.hasFrame {
            LiveFrame(live: model.live)
                .overlay { LiveTouch(model: model, focus: model.focus, neutral: model.neutral, showsFrames: choices.showsFocus) }
                .overlay {
                    // It belongs to the whole picture, as the lines do.
                    if choices.showsLastPhoto, !model.isZoomed {
                        PictureDrawing(choice: choices.picture, lastPhoto: model.lastPhotoImage, picture: settings.picture)
                    }
                }
                .scaleEffect(x: choices.isMirrored ? -1 : 1)
                .overlay {
                    // The lines belong to the whole picture, so they mean nothing in a magnified part.
                    if model.isZoomed {
                        EmptyView()
                    } else {
                        if choices.showsGuides {
                            OverlayDrawing(overlays: choices.overlaySet.overlays.filter { !settings.isEditingLines || $0.kind != .lines })
                        }
                        CropDrawing(crop: choices.overlaySet.crop)
                        if settings.isEditingLines { GuideEditor(settings: settings) }
                    }
                }
        } else {
            VStack(spacing: 12) {
                Image(systemName: model.isConnected ? "camera.viewfinder" : "cable.connector").font(.system(size: 40, weight: .light))
                Text(model.status).font(.title3).multilineTextAlignment(.center).frame(maxWidth: 420)
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Only this view and the readouts are drawn again for each frame.
private struct LiveFrame: View {
    @ObservedObject var live: LivePicture

    var body: some View {
        if let frame = live.frame {
            Image(decorative: frame, scale: 1).resizable().scaledToFit()
        }
    }
}

/// These are read, not pressed, so they sit on a standard material and not on glass.
private struct Readouts: View {
    @ObservedObject var live: LivePicture
    let choices: ScreenChoices

    var body: some View {
        if live.frame != nil {
            HStack(alignment: .bottom, spacing: 12) {
                if choices.showsHistogram {
                    HistogramView(histogram: live.histogram, hasColors: choices.histogramHasColors)
                        .frame(width: 184, height: 56)
                        .padding(12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
                if choices.tools.falseColor {
                    HStack(spacing: 14) {
                        ForEach(FalseColor.legend, id: \.name) { entry in
                            HStack(spacing: 7) {
                                RoundedRectangle(cornerRadius: Theme.notch)
                                    .fill(Color(red: Double(entry.color.0) / 255, green: Double(entry.color.1) / 255,
                                                blue: Double(entry.color.2) / 255))
                                    .frame(width: 14, height: 14)
                                Text(entry.name).font(Theme.text(12)).fixedSize()
                            }
                        }
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

private struct HistogramView: View {
    let histogram: Histogram
    let hasColors: Bool

    var body: some View {
        Canvas { context, size in
            func shape(_ heights: [Double]) -> Path {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (index, height) in heights.enumerated() {
                    path.addLine(to: CGPoint(x: size.width * CGFloat(index) / CGFloat(max(1, heights.count - 1)),
                                             y: size.height * (1 - height)))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                return path
            }
            guard hasColors else { return context.fill(shape(histogram.heights), with: .color(Theme.ink)) }
            context.blendMode = .plusLighter
            for (bins, color) in [(histogram.red, 0xE0392F), (histogram.green, 0x2FB457), (histogram.blue, 0x2F62FF)] {
                context.fill(shape(Histogram.heights(bins)), with: .color(Color(hex: color)))
            }
        }
        .accessibilityLabel("Histogram")
    }
}

private extension ScreenChoices.Corner {
    var alignment: Alignment {
        switch self {
        case .topLeft: .topLeading
        case .bottomLeft: .bottomLeading
        case .bottomRight: .bottomTrailing
        }
    }
}
