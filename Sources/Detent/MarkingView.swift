import Shoots
import SwiftUI

extension PhotoMarks.Color {
    /// The colors Lightroom uses for its labels.
    var shade: Color {
        switch self {
        case .red: return Color(red: 0.90, green: 0.30, blue: 0.28)
        case .yellow: return Color(red: 0.93, green: 0.79, blue: 0.25)
        case .green: return Color(red: 0.36, green: 0.75, blue: 0.36)
        case .blue: return Color(red: 0.33, green: 0.55, blue: 0.93)
        case .purple: return Color(red: 0.65, green: 0.45, blue: 0.88)
        }
    }
}

/// The two buttons beside the photos that switch marking on.
struct MarkSwitches: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let isRow: Bool

    var body: some View {
        let arrangement = isRow ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 6))
        GlassGroup(spacing: 4) { arrangement {
            ForEach(Array(settings.choices.markSets.enumerated()), id: \.offset) { index, set in
                let isOn = model.markSet == index
                Button { model.toggleMarking(index) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: set.symbol).font(.system(size: 14, weight: .medium))
                        // In a narrow strip the icon stands alone. The name is in the tip.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) { Text(set.name).fixedSize(); KeyCap(key: set.key) }
                            Text(set.name).fixedSize()
                            KeyCap(key: set.key)
                        }
                        .font(Theme.text(13, .medium))
                        .lineLimit(1)
                    }
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: isRow ? 44 : .infinity)
                    .foregroundStyle(isOn ? AnyShapeStyle(.black) : AnyShapeStyle(.primary))
                    .contentShape(Rectangle())
                    .floatingGlass(in: RoundedRectangle(cornerRadius: 14), tint: isOn ? .white.opacity(0.85) : nil, isInteractive: true)
                }
                .buttonStyle(.plain)
                .disabled(model.photos.isEmpty)
                .help("\(set.name): mark photos. Press \(set.key). Change the button in Settings, under Marking.")
                .accessibilityLabel(set.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        } }
    }
}

/// Four quarters over the photo. Touch anywhere in one, or press its key.
struct MarkOverlay: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var marks: MarkBook
    let photo: Photo
    let set: MarkSet

    var body: some View {
        GlassGroup { MarkQuarters { index in
            let button = set.buttons[index]
            Color.black.opacity(0.001)
                .overlay(alignment: MarkQuarters<EmptyView>.corners[index]) {
                    MarkChip(button: button, marks: marks[photo]).padding(16)
                }
                .contentShape(Rectangle())
                .onTapGesture { model.press(button) }
                .accessibilityElement()
                .accessibilityLabel(button.title(for: marks[photo]))
                .accessibilityAddTraits(button.isOn(marks[photo]) ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { model.press(button) }
        } }
        // A swipe goes through the photos, so that a finger never has to leave the picture.
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
            model.reviewNext(drag.translation.width < 0 ? 1 : -1)
        })
    }
}

/// Two rows of two with a hairline between them.
struct MarkQuarters<Quarter: View>: View {
    static var corners: [Alignment] { [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing] }

    @ViewBuilder let quarter: (Int) -> Quarter

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 1) { quarter(0); quarter(1) }
            HStack(spacing: 1) { quarter(2); quarter(3) }
        }
        .background {
            ZStack {
                Color.white.opacity(0.5).frame(width: 1)
                Color.white.opacity(0.5).frame(height: 1)
            }
            // Keeps the lines visible on a white picture.
            .shadow(color: .black.opacity(0.7), radius: 1)
        }
    }
}

struct MarkChip: View {
    let button: MarkButton
    let marks: PhotoMarks

    var body: some View {
        let isOn = button.isOn(marks)
        let tint = button.tint ?? (button.kind == .stepColor ? marks.color : button.color)
        HStack(spacing: 10) {
            KeyCap(key: button.key)
            icon
            Text(button.title(for: marks)).lineLimit(1)
        }
        .font(Theme.text(15, .medium))
        .foregroundStyle(isOn ? AnyShapeStyle(.black) : AnyShapeStyle(.primary))
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .floatingGlass(in: Capsule(), tint: isOn ? tint?.shade ?? .white.opacity(0.85) : nil, isInteractive: true)
    }

    @ViewBuilder private var icon: some View {
        switch button.kind {
        case .marks:
            if let flag = button.flag { Image(systemName: flag == .pick ? "flag.fill" : "xmark") }
            if let stars = button.stars { Image(systemName: stars > 0 ? "star.fill" : "star.slash") }
            if let color = button.color { dot(color) }
        case .stepFlag: Image(systemName: marks.flag == .reject ? "xmark" : marks.flag == .pick ? "flag.fill" : "flag")
        case .stepStars: Image(systemName: marks.stars > 0 ? "star.fill" : "star")
        case .stepColor: if let color = marks.color { dot(color) } else { Image(systemName: "circle.dashed") }
        case .clear: Image(systemName: "eraser")
        case .next: Image(systemName: "arrow.right")
        case .previous: Image(systemName: "arrow.left")
        }
    }

    private func dot(_ color: PhotoMarks.Color) -> some View {
        Circle().fill(color.shade).overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 1)).frame(width: 15, height: 15)
    }
}

/// The marks of a photo in a few points of space.
struct MarkBadge: View {
    let marks: PhotoMarks

    var body: some View {
        if !marks.isEmpty {
            HStack(spacing: 5) {
                if let flag = marks.flag { Image(systemName: flag == .pick ? "flag.fill" : "xmark") }
                if marks.stars > 0 {
                    HStack(spacing: 2) { Text("\(marks.stars)").monospacedDigit(); Image(systemName: "star.fill") }
                }
                if let color = marks.color { Circle().fill(color.shade).frame(width: 10, height: 10) }
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(.regularMaterial, in: Capsule())
            .accessibilityElement()
            .accessibilityLabel([marks.flag?.rawValue, marks.stars > 0 ? "\(marks.stars) stars" : nil, marks.color?.rawValue]
                .compactMap { $0 }.joined(separator: ", "))
        }
    }
}
