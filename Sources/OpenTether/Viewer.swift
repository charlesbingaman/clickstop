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
            Color.black
            picture
            if model.isShooting { Color.black.opacity(0.35).allowsHitTesting(false) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottomLeading) { readouts.padding(16) }
        .overlay(alignment: .topTrailing) {
            if model.isConnected {
                HStack(alignment: .top, spacing: 10) {
                    if showsTools { ToolTray(model: model, settings: settings) }
                    ToolRail(model: model, settings: settings, showsTools: $showsTools)
                }
                .padding(16)
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 10) {
                if let reviewed = model.reviewed {
                    Button("\(reviewed.name). Back to live view", action: model.closeReview)
                        .buttonStyle(PillButton())
                }
                if let problem = model.problem {
                    Button { model.dismissProblem() } label: {
                        Text(problem).multilineTextAlignment(.leading).frame(maxWidth: 460)
                    }
                    .buttonStyle(PillButton(fill: Theme.accent, ink: Theme.ground))
                    .help("Click to hide")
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
                .overlay { if choices.showsGuides { Guides(lines: choices.guides) } }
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
                        .background(Theme.glass, in: RoundedRectangle(cornerRadius: 12))
                }
                if choices.tools.falseColor {
                    HStack(spacing: 14) {
                        ForEach(FalseColor.legend, id: \.name) { entry in
                            HStack(spacing: 7) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(red: Double(entry.color.0) / 255, green: Double(entry.color.1) / 255,
                                                blue: Double(entry.color.2) / 255))
                                    .frame(width: 14, height: 14)
                                Text(entry.name).font(.system(size: 13)).fixedSize()
                            }
                        }
                    }
                    .padding(12)
                    .background(Theme.glass, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

struct PillButton: ButtonStyle {
    var fill = Theme.ink
    var ink = Theme.ground

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(fill.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 22))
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

private struct Guides: View {
    let lines: GuideLines

    var body: some View {
        Canvas { context, size in
            var path = Path()
            func cross(at fractions: [CGFloat]) {
                for fraction in fractions {
                    path.move(to: CGPoint(x: size.width * fraction, y: 0))
                    path.addLine(to: CGPoint(x: size.width * fraction, y: size.height))
                    path.move(to: CGPoint(x: 0, y: size.height * fraction))
                    path.addLine(to: CGPoint(x: size.width, y: size.height * fraction))
                }
            }
            switch lines {
            case .thirds: cross(at: [1 / 3, 2 / 3])
            case .golden: cross(at: [0.382, 0.618])
            case .center: cross(at: [0.5])
            case .diagonal:
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.move(to: CGPoint(x: size.width, y: 0))
                path.addLine(to: CGPoint(x: 0, y: size.height))
            }
            context.stroke(path, with: .color(.white.opacity(0.45)), lineWidth: 1)
        }
        .allowsHitTesting(false)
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
