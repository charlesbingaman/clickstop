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

    static let keys = ["R", "B"]

    var body: some View {
        let arrangement = isRow ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 6))
        arrangement {
            ForEach(Array(settings.choices.markSets.enumerated()), id: \.offset) { index, set in
                let isOn = model.markSet == index
                Button { model.toggleMarking(index) } label: {
                    HStack(spacing: 6) {
                        Text(set.name).font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                        if isRow { ViewThatFits { KeyCap(key: Self.keys[index]); EmptyView() } } else { KeyCap(key: Self.keys[index]) }
                    }
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 42, maxHeight: isRow ? 42 : .infinity)
                    .foregroundStyle(isOn ? Theme.ground : Theme.ink)
                    .background(isOn ? Theme.ink : Theme.panel, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.photos.isEmpty)
                .help("\(set.name): mark photos with keys 1 to 4. Press \(Self.keys[index]).")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .opacity(model.photos.isEmpty ? 0.45 : 1)
    }
}

/// Four quarters over the photo. Touch anywhere in one, or press its number.
struct MarkOverlay: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var marks: MarkBook
    let photo: Photo
    let set: MarkSet
    let act: (MarkAction) -> Void

    private static let corners: [Alignment] = [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing]

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 1) { quarter(0); quarter(1) }
            HStack(spacing: 1) { quarter(2); quarter(3) }
        }
        .background(alignment: .center) {
            ZStack {
                Color.white.opacity(0.22).frame(width: 1)
                Color.white.opacity(0.22).frame(height: 1)
            }
        }
        // A swipe goes through the photos, so that a finger never has to leave the picture.
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
            model.reviewNext(drag.translation.width < 0 ? 1 : -1)
        })
    }

    private func quarter(_ index: Int) -> some View {
        let action = set.actions[index]
        let current = marks[photo]
        let isOn = action.isOn(current)
        return Color.black.opacity(0.001)
            .overlay(alignment: Self.corners[index]) {
                HStack(spacing: 10) {
                    KeyCap(key: "\(index + 1)")
                    MarkIcon(action: action, marks: current)
                    Text(title(action, current)).lineLimit(1)
                }
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isOn ? Theme.ground : Theme.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(isOn ? Theme.ink : Theme.glass, in: RoundedRectangle(cornerRadius: 14))
                .padding(16)
            }
            .contentShape(Rectangle())
            .onTapGesture { act(action) }
            .accessibilityElement()
            .accessibilityLabel(action.title)
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { act(action) }
    }

    /// The button that steps through the flags says which one is set.
    private func title(_ action: MarkAction, _ marks: PhotoMarks) -> String {
        guard action == .pickOrReject, let flag = marks.flag else { return action.title }
        return flag == .pick ? "Picked" : "Rejected"
    }
}

private struct MarkIcon: View {
    let action: MarkAction
    let marks: PhotoMarks

    var body: some View {
        if let color = action.color {
            Circle().fill(color.shade).frame(width: 16, height: 16)
        } else {
            Image(systemName: symbol)
        }
    }

    private var symbol: String {
        switch action {
        case .pickOrReject: return marks.flag == .reject ? "xmark" : marks.flag == .pick ? "flag.fill" : "flag"
        case .pick: return "flag.fill"
        case .reject: return "xmark"
        case .clear: return "eraser"
        default: return "star.fill"
        }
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
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(Theme.glass, in: Capsule())
            .accessibilityElement()
            .accessibilityLabel([marks.flag?.rawValue, marks.stars > 0 ? "\(marks.stars) stars" : nil, marks.color?.rawValue]
                .compactMap { $0 }.joined(separator: ", "))
        }
    }
}

/// Chooses what the buttons of both sets do.
struct MarkSettings: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        ForEach(settings.choices.markSets.indices, id: \.self) { index in
            Section("Filmstrip button \(MarkSwitches.keys[index])") {
                TextField("Name", text: $settings.choices.markSets[index].name)
                ForEach(0..<4, id: \.self) { button in
                    Picker("Key \(button + 1)", selection: $settings.choices.markSets[index].actions[button]) {
                        ForEach(MarkAction.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
        }
        Section {
            Toggle("Go to the next photo after marking", isOn: $settings.choices.advancesAfterMarking)
        } footer: {
            Text("Marks are passed on to Lightroom Classic. Rejecting never deletes a photo.")
        }
    }
}
