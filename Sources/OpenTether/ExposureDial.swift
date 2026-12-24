import CanonPTP
import SwiftUI

extension CanonProperty {
    var title: String {
        switch self {
        case .shutterSpeed: return "Shutter"
        case .aperture: return "Aperture"
        case .iso: return "ISO"
        case .whiteBalance: return "White balance"
        case .exposureMode: return "Shooting mode"
        default: return "Compensation"
        }
    }

    var key: String {
        switch self {
        case .shutterSpeed: return "S"
        case .aperture: return "A"
        case .iso: return "I"
        case .whiteBalance: return "W"
        default: return "C"
        }
    }
}

/// One camera setting on a scale. Scroll over it, drag it, tap a value, or press its
/// key and then the arrow keys.
struct ExposureDial: View {
    @ObservedObject var model: ShootingModel
    let property: CanonProperty
    let isActive: Bool
    let textSize: CGFloat
    let activate: () -> Void

    /// How far a finger moves for one step.
    private let stride: CGFloat = 44
    @ViewState private var dragStart: Int?
    @ViewState private var shift: CGFloat = 0

    private var choices: [UInt32] { model.state.choices[property] ?? [] }
    private var index: Int? { model.value(of: property).flatMap { choices.firstIndex(of: $0) } }

    var body: some View {
        // Five dials above each other in a small window need the tighter one.
        ViewThatFits(in: .vertical) {
            content(isTight: false)
            content(isTight: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isActive ? Theme.raised : Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .simultaneousGesture(drag)
        .onHover { if $0 { activate() } }
        .opacity(choices.isEmpty ? 0.55 : 1)
        .help(choices.isEmpty ? "The camera sets this itself in this shooting mode." : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(property.title)
        .accessibilityValue(text(model.value(of: property)))
        .accessibilityAdjustableAction { direction in
            model.step(property, by: direction == .increment ? 1 : -1)
        }
    }

    private func content(isTight: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(property.title).font(.system(size: 14)).foregroundStyle(Theme.soft)
                KeyCap(key: property.key)
            }
            Spacer(minLength: 0)
            GeometryReader { area in
                // Two values on each side, or one where two would be too small to read.
                let reach = area.size.width < 280 ? 1 : 2
                // The chosen value gets the room of about two others.
                let share = area.size.width / (CGFloat(reach) * 2 + 1.9)
                HStack(spacing: 0) {
                    ForEach(Array(-reach...reach), id: \.self) { offset in
                        value(at: offset).frame(width: offset == 0 ? share * 1.9 : share)
                    }
                }
                .offset(x: shift)
            }
            .frame(height: isTight ? 44 : 52)
            Spacer(minLength: 0)
            Scale().frame(height: isTight ? 10 : 16).padding(.horizontal, 12)
        }
        .padding(.top, isTight ? 6 : 14)
        .padding(.bottom, isTight ? 4 : 8)
    }

    private func value(at offset: Int) -> some View {
        let position = index.map { $0 + offset }
        let choice = position.flatMap { choices.indices.contains($0) ? choices[$0] : nil }
        let shown = offset == 0 ? text(model.value(of: property)) : text(choice, isEmptyWhenMissing: true)
        return Button {
            activate()
            if let choice, offset != 0 { model.set(property, to: choice) }
        } label: {
            Text(shown)
                .font(.system(size: offset == 0 ? textSize : 15, weight: offset == 0 ? .semibold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 3)
                .foregroundStyle(offset == 0 ? Theme.ink : abs(offset) == 1 ? Theme.soft : Theme.faint)
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func text(_ value: UInt32?, isEmptyWhenMissing: Bool = false) -> String {
        value.map { ExposureLabel.text(for: $0, of: property) } ?? (isEmptyWhenMissing ? "" : "–")
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { move in
                guard let start = dragStart ?? index else { return }
                if dragStart == nil {
                    dragStart = start
                    activate()
                }
                let wanted = start - Int((move.translation.width / stride).rounded())
                let target = min(max(wanted, 0), choices.count - 1)
                if target != index { model.set(property, to: choices[target]) }
                let rest = move.translation.width + CGFloat(target - start) * stride
                shift = min(max(rest, -stride / 2), stride / 2)
            }
            .onEnded { _ in
                dragStart = nil
                withAnimation(.easeOut(duration: 0.12)) { shift = 0 }
            }
    }
}

private struct Scale: View {
    var body: some View {
        Canvas { context, size in
            for tick in -5...5 where tick != 0 {
                let x = size.width / 2 + CGFloat(tick) * size.width / 11
                let top = size.height * (tick % 2 == 0 ? 0.375 : 0.625)
                context.fill(Path(CGRect(x: x, y: top, width: 1.5, height: size.height - top)), with: .color(Theme.line))
            }
            context.fill(Path(CGRect(x: size.width / 2 - 1.5, y: 0, width: 3, height: size.height)), with: .color(Theme.ink))
        }
        .accessibilityHidden(true)
    }
}
