import LiveTools
import SwiftUI

extension ScreenSettings {
    /// Starts from the grid on screen, so its lines can be moved or removed one by one.
    func editLines() {
        if choices.lines.isEmpty, choices.showsGuides { choices.lines = choices.guides.lines }
        choices.guides = .custom
        choices.showsGuides = true
        selectedLine = choices.lines.last?.id
        isEditingLines = true
    }

    func stopEditingLines() {
        isEditingLines = false
        selectedLine = nil
    }

    func addLine(_ line: GuideLine) {
        choices.lines.append(line)
        selectedLine = line.id
    }

    var selected: GuideLine? { choices.lines.first { $0.id == selectedLine } }

    func duplicateLine() {
        if let selected { addLine(selected.copy()) }
    }

    func removeLine() {
        choices.lines.removeAll { $0.id == selectedLine }
        selectedLine = choices.lines.last?.id
    }

    func changeLine(_ change: (GuideLine) -> GuideLine) {
        guard let index = choices.lines.firstIndex(where: { $0.id == selectedLine }) else { return }
        choices.lines[index] = change(choices.lines[index])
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

    var body: some View {
        Canvas { context, size in
            for line in lines {
                let (start, end) = line.edges(in: size)
                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                // A dark edge keeps a white line visible on a white wall.
                context.stroke(path, with: .color(.black.opacity(0.35)), lineWidth: line.id == selected ? 4 : 2.5)
                context.stroke(path, with: .color(line.id == selected ? Theme.accent : .white.opacity(0.7)),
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
        HStack(spacing: 6) {
            Menu {
                Button("Vertical") { settings.addLine(.vertical(at: 0.5)) }
                Button("Horizontal") { settings.addLine(.horizontal(at: 0.5)) }
                Button("Diagonal") { settings.addLine(.init(from: CGPoint(x: 0.3, y: 0.7), to: CGPoint(x: 0.7, y: 0.3))) }
                if !settings.choices.lines.isEmpty {
                    Divider()
                    Button("Remove all lines", role: .destructive) { settings.choices.lines.removeAll() }
                }
            } label: { label("Add line", "plus") }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            if let line = settings.selected {
                button("Copy", "plus.square.on.square", settings.duplicateLine)
                button("Remove", "trash", settings.removeLine)
                HStack(spacing: 0) {
                    turnButton("minus", by: -0.1)
                    Text(String(format: "%.1f°", line.angle(in: settings.pictureSize)))
                        .monospacedDigit().frame(width: 62)
                        .help("Scroll over the picture to turn the line.")
                    turnButton("plus", by: 0.1)
                }
                .background(Theme.key, in: RoundedRectangle(cornerRadius: Theme.control))
            }
            Button(action: settings.stopEditingLines) {
                Text("Done").fontWeight(.semibold).foregroundStyle(Theme.ground).padding(.horizontal, 18).frame(height: 44)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: Theme.control))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .font(Theme.text(15))
        .foregroundStyle(Theme.ink)
        .padding(8)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
    }

    private func label(_ name: String, _ symbol: String) -> some View {
        Label(name, systemImage: symbol).padding(.horizontal, 12).frame(height: 44).contentShape(Rectangle())
    }

    private func button(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { label(name, symbol) }.buttonStyle(.plain)
    }

    private func turnButton(_ symbol: String, by degrees: Double) -> some View {
        Button { settings.turnLine(by: degrees) } label: {
            Image(systemName: symbol).frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(degrees > 0 ? "Turn left a little" : "Turn right a little")
    }
}
