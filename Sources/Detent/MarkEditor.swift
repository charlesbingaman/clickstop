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
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                Picker("Button to set up", selection: $setIndex) {
                    ForEach(0..<2, id: \.self) { index in
                        Label(settings.choices.markSets[index].name, systemImage: settings.choices.markSets[index].symbol).tag(index)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.large)
                preview
            }
            .padding([.horizontal, .top], 20)
            Form {
                Section("Button by the Photos") {
                    TextField("Name", text: chosen.name)
                    Picker("Icon", selection: chosen.symbol) {
                        ForEach(Self.symbols, id: \.self) { Image(systemName: $0).tag($0) }
                    }
                    Picker("Shortcut", selection: chosen.key) {
                        let taken = settings.choices.markSets[1 - setIndex].key
                        ForEach(Self.freeKeys.filter { $0 != taken }, id: \.self) { Text($0).tag($0) }
                    }
                    LabeledContent("Start from") {
                        Menu("Ready-Made Set") {
                            ForEach(MarkSet.library, id: \.name) { ready in
                                Button(ready.name, systemImage: ready.symbol) { use(ready) }
                            }
                        }
                        .fixedSize()
                    }
                }
                inspector
            }
            .formStyle(.grouped)
            .frame(height: 400)
        }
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
                    .overlay { if quarter == index { Rectangle().strokeBorder(.tint, lineWidth: 3) } }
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
        .frame(height: 220)
        // As on the shooting screen, which is always dark.
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelCorner))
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

    @ViewBuilder private var inspector: some View {
        let kind = button.wrappedValue.kind
        Section {
            Picker("When pressed", selection: button.kind) {
                ForEach(MarkButton.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if kind == .marks {
                Picker("Flag", selection: button.flag) {
                    Text("Leave as is").tag(PhotoMarks.Flag?.none)
                    Text("Pick").tag(PhotoMarks.Flag?.some(.pick))
                    Text("Reject").tag(PhotoMarks.Flag?.some(.reject))
                }
                Picker("Stars", selection: button.stars) {
                    Text("Leave as is").tag(Int?.none)
                    ForEach(1...5, id: \.self) { Text(String(repeating: "★", count: $0)).tag(Int?.some($0)) }
                }
                colors("Color label", \.color)
            }
            if ![.next, .previous, .clear].contains(kind) { colors("Button color when on", \.tint) }
            if ![.next, .previous].contains(kind) { Toggle("Then go to the next photo", isOn: button.movesOn) }
        } header: {
            Text("Quarter \(quarter + 1)")
        }
        Section {
            TextField("Label", text: button.label, prompt: Text(automaticLabel))
            TextField("Key", text: Binding(get: { button.wrappedValue.key }, set: setKey))
            if chosen.wrappedValue.repeatsKey(of: quarter) {
                Label("Another quarter has the same key, so only the first one will answer.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.alert)
            }
        } footer: {
            Text("Click a quarter to change it, or drag it onto another to swap them. Marks go on to Lightroom Classic. Rejecting never deletes a photo.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
        }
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

    /// Swatches, as for tags in the Finder. A second click takes the choice away.
    private func colors(_ title: String, _ path: WritableKeyPath<MarkButton, PhotoMarks.Color?>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 2) {
                ForEach(PhotoMarks.Color.allCases, id: \.self) { color in
                    let isOn = button.wrappedValue[keyPath: path] == color
                    Button { toggle(path, color) } label: {
                        Circle().fill(color.shade).frame(width: 18, height: 18)
                            .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.black) } }
                            .frame(width: 30, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(color.rawValue.capitalized)
                    .accessibilityLabel(color.rawValue.capitalized)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }
}
