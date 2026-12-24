import Shoots
import SwiftUI

/// Sets up the two marking buttons on a live preview: choose a quarter, and change what it does.
struct MarkEditor: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    @ViewState private var setIndex = 0
    @ViewState private var quarter = 0

    private static let symbols = ["star", "tag", "flag", "bolt", "person.2", "heart", "checkmark.seal", "eye",
                                  "circle.grid.2x2", "square.grid.2x2", "hand.thumbsup", "bookmark", "paintpalette",
                                  "trash", "tray.full", "star.leadinghalf.filled"]
    /// Letters that the shooting screen does not use already.
    private static let freeKeys = ["B", "D", "J", "K", "Q", "R", "X", "Y"]

    private var chosen: Binding<MarkSet> { $settings.choices.markSets[setIndex] }
    private var button: Binding<MarkButton> { chosen.buttons[quarter] }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 4) {
                ForEach(0..<2, id: \.self) { index in
                    let each = settings.choices.markSets[index]
                    segment(isOn: setIndex == index) { setIndex = index } label: {
                        Image(systemName: each.symbol)
                        Text(each.name)
                        KeyCap(key: each.key)
                    }
                }
            }
            .padding(4)
            .background(Theme.ground, in: RoundedRectangle(cornerRadius: Theme.panelCorner))

            HStack(spacing: 12) {
                field("Name", text: chosen.name)
                menu("Icon", Image(systemName: chosen.wrappedValue.symbol)) {
                    Picker("Icon", selection: chosen.symbol) {
                        ForEach(Self.symbols, id: \.self) { Image(systemName: $0).tag($0) }
                    }
                    .pickerStyle(.palette)
                }
                menu("Shortcut", Text(chosen.wrappedValue.key)) {
                    Picker("Shortcut", selection: chosen.key) {
                        let taken = settings.choices.markSets[1 - setIndex].key
                        ForEach(Self.freeKeys.filter { $0 != taken }, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
                menu("Start from", Text("A ready-made set")) {
                    ForEach(MarkSet.library, id: \.name) { ready in
                        Button { use(ready) } label: { Label(ready.name, systemImage: ready.symbol) }
                    }
                }
            }

            preview
            inspector
            Text("Click a quarter to change it, or drag it onto another to swap them. Marks go on to Lightroom Classic. Rejecting never deletes a photo.")
                .foregroundStyle(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.text(14))
        .foregroundStyle(Theme.ink)
        .padding(24)
    }

    /// The name, icon and buttons change. The shortcut stays, as the other button may use the new one.
    private func use(_ ready: MarkSet) {
        var new = ready
        new.key = chosen.wrappedValue.key
        chosen.wrappedValue = new
    }

    // MARK: Preview

    private var preview: some View {
        ZStack {
            Theme.photoGround
            if let picture = model.lastPhotoImage ?? model.photos.lazy.compactMap(\.preview).first {
                Image(decorative: picture, scale: 1).resizable().scaledToFit()
            }
            MarkQuarters { index in
                let each = chosen.wrappedValue.buttons[index]
                Color.black.opacity(0.001)
                    .overlay(alignment: MarkQuarters<EmptyView>.corners[index]) {
                        // The chosen button is shown as it looks when its marks are on.
                        MarkChip(button: each, marks: quarter == index ? each.apply(to: PhotoMarks()) : PhotoMarks()).padding(12)
                    }
                    .overlay { if quarter == index { Rectangle().strokeBorder(Theme.ink, lineWidth: 2) } }
                    .contentShape(Rectangle())
                    .onTapGesture { quarter = index }
                    .draggable("\(index)") { MarkChip(button: each, marks: PhotoMarks()) }
                    .dropDestination(for: String.self) { items, _ in
                        guard let from = items.first.flatMap(Int.init), (0..<4).contains(from), from != index else { return false }
                        swap(from, index)
                        return true
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Button \(index + 1), \(each.title())")
                    .accessibilityAddTraits(quarter == index ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { quarter = index }
            }
        }
        .frame(height: 290)
        .clipShape(RoundedRectangle(cornerRadius: Theme.control))
    }

    /// The keys stay in their corners, so that 1 is always at the top left.
    private func swap(_ a: Int, _ b: Int) {
        var buttons = chosen.wrappedValue.buttons
        buttons.swapAt(a, b)
        let key = buttons[a].key
        buttons[a].key = buttons[b].key
        buttons[b].key = key
        chosen.wrappedValue.buttons = buttons
        quarter = b
    }

    // MARK: One button

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                menu("When pressed", Text(button.wrappedValue.kind.rawValue)) {
                    Picker("When pressed", selection: button.kind) {
                        ForEach(MarkButton.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
                field("Label", text: button.label, prompt: automaticLabel)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Key").foregroundStyle(Theme.soft)
                    TextField("Key", text: Binding(get: { button.wrappedValue.key }, set: setKey))
                        .textFieldStyle(.plain).labelsHidden().multilineTextAlignment(.center)
                        .modifier(FieldLook())
                        .frame(width: 56)
                }
            }
            if chosen.wrappedValue.repeatsKey(of: quarter) {
                Label("Another quarter has the same key, so only the first one will answer.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.alert)
            }
            if button.wrappedValue.kind == .marks {
                HStack(spacing: 20) {
                    choices("Flag") {
                        choice(isOn: button.wrappedValue.flag == .pick, "Pick") { toggle(\.flag, .pick) } label: { Image(systemName: "flag.fill") }
                        choice(isOn: button.wrappedValue.flag == .reject, "Reject") { toggle(\.flag, .reject) } label: { Image(systemName: "xmark") }
                    }
                    choices("Stars") {
                        ForEach(1...5, id: \.self) { count in
                            choice(isOn: button.wrappedValue.stars == count, "\(count) stars") { toggle(\.stars, count) } label: {
                                Text("\(count)").monospacedDigit()
                            }
                        }
                    }
                }
                colors("Color label", \.color)
            }
            HStack(alignment: .bottom, spacing: 20) {
                if ![.next, .previous, .clear].contains(button.wrappedValue.kind) { colors("Button color when on", \.tint) }
                Spacer(minLength: 0)
                if ![.next, .previous].contains(button.wrappedValue.kind) {
                    Toggle("Then go to the next photo", isOn: button.movesOn).toggleStyle(.switch).frame(minHeight: 40)
                }
            }
        }
        .padding(16)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.panelCorner))
    }

    private var automaticLabel: String {
        var plain = button.wrappedValue
        plain.label = ""
        return plain.title()
    }

    private func setKey(_ text: String) {
        // The newest character counts, so typing over the old key works.
        guard let last = text.uppercased().last(where: { $0.isLetter || $0.isNumber }) else { return }
        button.wrappedValue.key = String(last)
    }

    private func toggle<Value: Equatable>(_ path: WritableKeyPath<MarkButton, Value?>, _ value: Value) {
        button.wrappedValue[keyPath: path] = button.wrappedValue[keyPath: path] == value ? nil : value
    }

    // MARK: Parts

    private func colors(_ title: String, _ path: WritableKeyPath<MarkButton, PhotoMarks.Color?>) -> some View {
        choices(title) {
            ForEach(PhotoMarks.Color.allCases, id: \.self) { color in
                choice(isOn: button.wrappedValue[keyPath: path] == color, color.rawValue.capitalized) { toggle(path, color) } label: {
                    Circle().fill(color.shade).frame(width: 18, height: 18)
                }
            }
        }
    }

    private func choices<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(Theme.soft)
            HStack(spacing: 4, content: content)
        }
    }

    private func choice<Label: View>(isOn: Bool, _ name: String, _ action: @escaping () -> Void,
                                     @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            label()
                .frame(width: 44, height: 40)
                .background(isOn ? Theme.key : Theme.ground, in: RoundedRectangle(cornerRadius: Theme.control))
                .overlay(RoundedRectangle(cornerRadius: Theme.control).strokeBorder(isOn ? Theme.ink : .clear, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func segment<Label: View>(isOn: Bool, _ action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            HStack(spacing: 8, content: label)
                .font(Theme.text(15, .medium))
                .foregroundStyle(isOn ? Theme.ink : Theme.soft)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isOn ? Theme.key : .clear, in: RoundedRectangle(cornerRadius: Theme.control))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func field(_ title: String, text: Binding<String>, prompt: String = "") -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(Theme.soft)
            TextField(title, text: text, prompt: Text(prompt).foregroundStyle(Theme.faint))
                .textFieldStyle(.plain).labelsHidden().modifier(FieldLook())
        }
    }

    private func menu<Shown: View, Content: View>(_ title: String, _ shown: Shown, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(Theme.soft)
            Menu(content: content) {
                HStack(spacing: 8) { shown.lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)) }
                    .modifier(FieldLook())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(title)
        }
    }
}

private struct FieldLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Theme.ground, in: RoundedRectangle(cornerRadius: Theme.control))
            .overlay(RoundedRectangle(cornerRadius: Theme.control).strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
    }
}
