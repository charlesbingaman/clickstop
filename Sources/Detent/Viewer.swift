import LiveTools
import SwiftUI

/// The live view, or a photo being looked at, with the chosen assistants on top.
struct Viewer: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @Binding var showsTools: Bool

    private var choices: ScreenChoices { settings.choices }

    var body: some View {
        ZStack {
            // Photos sit on a neutral gray, so that nothing colored touches them.
            if model.frame != nil || model.reviewed != nil { Theme.photoGround } else { Theme.panel }
            picture
            if model.isShooting { Color.black.opacity(0.35).allowsHitTesting(false) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.control))
        .overlay(alignment: .bottomLeading) { if !settings.isEditingLines { readouts.padding(16) } }
        .overlay(alignment: .bottom) { if settings.isEditingLines, !model.isZoomed { GuideBar(settings: settings).padding(16) } }
        .overlay(alignment: .topTrailing) {
            if model.isConnected, !settings.isEditingLines, model.markSet == nil {
                HStack(alignment: .top, spacing: 10) {
                    if showsTools { ToolTray(model: model, settings: settings) }
                    ToolRail(model: model, settings: settings, showsTools: $showsTools)
                }
                .padding(16)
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
                    .font(Theme.text(14)).monospacedDigit().lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(Theme.glass, in: RoundedRectangle(cornerRadius: Theme.control))
                    .padding(16)
                    // Leaves the corners to the marking buttons.
                    .padding(.horizontal, model.markSet == nil ? 0 : 190)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 10) {
                if model.reviewed != nil {
                    Button("Back to live view", action: model.closeReview)
                        .buttonStyle(BarButton())
                }
                if let problem = model.problem {
                    Button { model.dismissProblem() } label: {
                        Label { Text(problem).multilineTextAlignment(.leading) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                            .frame(maxWidth: 460)
                    }
                    .buttonStyle(BarButton(fill: Theme.raised, ink: Theme.alert))
                    .help("Click to hide")
                    if model.canSkipFocus {
                        Button("Take it without focusing") { model.takePhoto(autofocus: false) }.buttonStyle(BarButton())
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder private var picture: some View {
        if model.reviewed != nil {
            if let image = model.reviewImage {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                ProgressView()
            }
        } else if let frame = model.frame {
            Image(decorative: frame, scale: 1)
                .resizable()
                .scaledToFit()
                .overlay {
                    if choices.showsLastPhoto, let last = model.lastPhotoImage {
                        Image(decorative: last, scale: 1).resizable().scaledToFit().opacity(0.45)
                    }
                }
                .scaleEffect(x: choices.isMirrored ? -1 : 1)
                .overlay {
                    // The lines belong to the whole picture, so they mean nothing in a magnified part.
                    if model.isZoomed {
                        EmptyView()
                    } else if settings.isEditingLines {
                        GuideEditor(settings: settings)
                    } else if choices.showsGuides {
                        GuideDrawing(lines: choices.guides == .custom ? choices.lines : choices.guides.lines)
                    }
                }
                .overlay { if let ratio = choices.crop.ratio { CropMask(ratio: ratio) } }
        } else {
            Text(model.status).font(.title3).foregroundStyle(Theme.soft)
        }
    }

    @ViewBuilder private var readouts: some View {
        if model.frame != nil, model.reviewed == nil {
            HStack(alignment: .bottom, spacing: 12) {
                if choices.showsHistogram {
                    HistogramView(heights: model.histogram.heights)
                        .frame(width: 184, height: 56)
                        .padding(12)
                        .background(Theme.glass, in: RoundedRectangle(cornerRadius: Theme.control))
                }
                if choices.tools.falseColor {
                    HStack(spacing: 14) {
                        ForEach(FalseColor.legend, id: \.name) { entry in
                            HStack(spacing: 7) {
                                RoundedRectangle(cornerRadius: Theme.notch)
                                    .fill(Color(red: Double(entry.color.0) / 255, green: Double(entry.color.1) / 255,
                                                blue: Double(entry.color.2) / 255))
                                    .frame(width: 14, height: 14)
                                Text(entry.name).font(Theme.text(13)).fixedSize()
                            }
                        }
                    }
                    .padding(12)
                    .background(Theme.glass, in: RoundedRectangle(cornerRadius: Theme.control))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

struct BarButton: ButtonStyle {
    var fill = Theme.ink
    var ink = Theme.ground

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.text(15, .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(fill.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: Theme.panelCorner))
    }
}

private struct HistogramView: View {
    let heights: [Double]

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            for (index, height) in heights.enumerated() {
                path.addLine(to: CGPoint(x: size.width * CGFloat(index) / CGFloat(max(1, heights.count - 1)),
                                         y: size.height * (1 - height)))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            context.fill(path, with: .color(Theme.ink))
        }
        .accessibilityLabel("Histogram")
    }
}

private struct CropMask: View {
    let ratio: Double

    var body: some View {
        Canvas { context, size in
            let width = min(size.width, size.height * ratio), height = width / ratio
            let inside = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
            var outside = Path(CGRect(origin: .zero, size: size))
            outside.addRect(inside)
            context.fill(outside, with: .color(.black.opacity(0.62)), style: FillStyle(eoFill: true))
            context.stroke(Path(inside), with: .color(.white), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}
