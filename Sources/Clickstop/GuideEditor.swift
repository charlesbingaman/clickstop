import LiveTools
import SwiftUI
import Words

extension ScreenSettings {
    /// Starts with one line, ready to be dragged.
    func editLines() {
        change(loc("Add Line")) {
            if $0.lines.isEmpty { $0.lines = [.vertical(at: 1 / 3)] }
            if let index = $0.overlaySet.overlays.firstIndex(where: { $0.kind == .lines }) { $0.overlaySet.overlays[index].isOn = true }
            $0.showsGuides = true
        }
        selectedLine = choices.lines.last?.id
        isEditingLines = true
    }

    func stopEditingLines() {
        isEditingLines = false
        selectedLine = nil
    }

    func addLine(_ line: GuideLine) {
        change(loc("Add Line")) { $0.lines.append(line) }
        selectedLine = line.id
    }

    var selected: GuideLine? { choices.lines.first { $0.id == selectedLine } }

    func duplicateLine() {
        if let selected { addLine(selected.copy()) }
    }

    func removeLine() {
        let id = selectedLine
        change(loc("Remove Line")) { $0.lines.removeAll { $0.id == id } }
        selectedLine = choices.lines.last?.id
    }

    func changeLine(_ body: (GuideLine) -> GuideLine) {
        guard let index = choices.lines.firstIndex(where: { $0.id == selectedLine }) else { return }
        let line = body(choices.lines[index])
        change(loc("Move Line")) { $0.lines[index] = line }
    }

    func turnLine(by degrees: Double) { changeLine { $0.turned(by: degrees, in: pictureSize) } }

    /// One point on the screen at a time.
    func nudgeLine(x: Double, y: Double) {
        changeLine { $0.moved(x: x / max(pictureSize.width, 1), y: y / max(pictureSize.height, 1)) }
    }
}

/// The user's own lines, with handles to drag. Two fingers turn the chosen line.
struct GuideEditor: View {
    @ObservedObject var settings: ScreenSettings

    /// What the finger holds, as it was when the drag began.
    @ViewState private var held: (line: GuideLine, part: GuideLine.Part)?
    @ViewState private var turned = 0.0

    var body: some View {
        GeometryReader { space in
            ZStack {
                Color.black.opacity(0.001) // takes the touches between the lines
                GuideDrawing(lines: settings.choices.lines, selected: settings.selectedLine)
                if let line = settings.selected {
                    ForEach([line.start, line.end].indices, id: \.self) { index in
                        let point = index == 0 ? line.start : line.end
                        Circle()
                            .fill(Theme.accent)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                            .frame(width: 22, height: 22)
                            .shadow(color: .black.opacity(0.5), radius: 3)
                            .position(x: point.x * space.size.width, y: point.y * space.size.height)
                    }
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(drag(in: space.size))
            .simultaneousGesture(turn)
            .onAppear { settings.pictureSize = space.size }
            .onChange(of: space.size) { _, size in settings.pictureSize = size }
        }
    }

    private func drag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if held == nil {
                    guard let found = line(at: value.startLocation, in: size) else {
                        if settings.selectedLine != nil { settings.selectedLine = nil }
                        return
                    }
                    held = found
                    settings.selectedLine = found.line.id
                }
                // The second finger of a turn would drag the line away.
                guard let held, turned == 0, value.translation != .zero else { return }
                settings.changeLine { _ in
                    held.line.dragged(held.part, x: value.translation.width / size.width,
                                      y: value.translation.height / size.height, in: size)
                }
            }
            .onEnded { _ in held = nil }
    }

    private var turn: some Gesture {
        RotateGesture()
            .onChanged { value in
                settings.turnLine(by: turned - value.rotation.degrees)
                turned = value.rotation.degrees
            }
            .onEnded { _ in turned = 0 }
    }

    /// The chosen line comes first, so that crossing lines can be told apart.
    private func line(at place: CGPoint, in size: CGSize) -> (line: GuideLine, part: GuideLine.Part)? {
        if let selected = settings.selected, let hit = selected.part(near: place, in: size), hit.part != .whole {
            return (selected, hit.part)
        }
        return settings.choices.lines
            .compactMap { line in line.part(near: place, in: size).map { (line, $0) } }
            .min { $0.1.distance < $1.1.distance }
            // The handles of other lines are hidden, so they only move as a whole.
            .map { ($0.0, .whole) }
    }
}

struct GuideDrawing: View {
    let lines: [GuideLine]
    var selected: UUID?

    @Environment(\.looked) private var looked

    var body: some View {
        Canvas { context, size in
            for line in lines {
                let (start, end) = line.edges(in: size)
                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                // A dark edge keeps a white line visible on a white wall.
                context.stroke(path, with: .color(.black.opacity(0.35)), lineWidth: line.id == selected ? 4 : 2.5)
                context.stroke(path, with: .color(line.id == selected ? looked[.accent] : .white.opacity(0.7)),
                               lineWidth: line.id == selected ? 2 : 1)
            }
        }
        .allowsHitTesting(false)
    }
}

/// What can be done with the lines, under the picture while they are being changed.
struct GuideBar: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        HStack(spacing: 12) {
            Menu("Add Line", systemImage: "plus") {
                Button("Vertical") { settings.addLine(.vertical(at: 0.5)) }
                Button("Horizontal") { settings.addLine(.horizontal(at: 0.5)) }
                Button("Diagonal") { settings.addLine(.init(from: CGPoint(x: 0.3, y: 0.7), to: CGPoint(x: 0.7, y: 0.3))) }
                if !settings.choices.lines.isEmpty {
                    Divider()
                    Button("Remove All Lines", role: .destructive) { settings.change(loc("Remove All Lines")) { $0.lines.removeAll() } }
                }
            }
            .menuStyle(.button)
            .fixedSize()
            if let line = settings.selected {
                Button("Duplicate", systemImage: "plus.square.on.square", action: settings.duplicateLine)
                Button("Remove", systemImage: "trash", action: settings.removeLine)
                HStack(spacing: 4) {
                    turnButton("minus", by: -0.1)
                    Text(String(format: "%.1f°", line.angle(in: settings.pictureSize)))
                        .monospacedDigit().frame(width: 54)
                        .help("Scroll over the picture to rotate the line.")
                    turnButton("plus", by: 0.1)
                }
            }
            Button("Done", action: settings.stopEditingLines).buttonStyle(.keyed(.borderedProminent))
        }
        .buttonStyle(.keyed(.borderless))
        .controlSize(.large)
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 16)
        .frame(height: 52)
        .floatingGlass(in: Capsule())
    }

    private func turnButton(_ symbol: String, by degrees: Double) -> some View {
        Button { settings.turnLine(by: degrees) } label: {
            Image(systemName: symbol).frame(width: 36, height: 44).contentShape(Rectangle())
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(degrees > 0 ? loc("Rotate left a little") : loc("Rotate right a little"))
    }
}
