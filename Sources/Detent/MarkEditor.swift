import AppKit
import Shoots
import SwiftUI
import UniformTypeIdentifiers

/// Sets up the marking buttons on a real photo: choose a zone, and change what it does.
struct MarkEditor: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let input: InputMonitor

    @ViewState private var zone = 0
    @ViewState private var picture: Picture?
    @ViewState private var isImporting = false
    @ViewState private var isExporting = false
    @ViewState private var problem: String?
    /// What it was like before, for Reset.
    @ViewState private var before: [MarkSet] = []
    @ViewState private var showsInspector = true

    /// Keys that no other control uses, on the shooting screen or while culling.
    private static let freeKeys = ["R", "B", "[", "]", "\\", "-", "="]
    static let symbols = ["star", "tag", "flag", "bolt", "person.2", "heart", "checkmark.seal", "eye", "square.stack.3d.down.right",
                          "circle.grid.2x2", "square.grid.2x2", "hand.thumbsup", "hand.thumbsdown", "bookmark", "paintpalette", "tray.full",
                          "star.leadinghalf.filled", "xmark", "checkmark", "questionmark", "photo.stack", "sparkles", "person", "camera", "crown", "scissors"]

    private var sets: [MarkSet] { settings.choices.markSets }
    private var index: Int { min(settings.editedMarkSet ?? 0, sets.count - 1) }
    private var set: Binding<MarkSet> {
        Binding(get: { sets[index] }, set: { new in change("Change Marking Button") { $0[index] = new } })
    }
    private func change(_ name: String, _ body: (inout [MarkSet]) -> Void) { settings.change(name) { body(&$0.markSets) } }
    private var button: Binding<MarkButton> {
        let zone = min(zone, set.wrappedValue.buttons.count - 1)
        return Binding(get: { set.wrappedValue.buttons[zone] }, set: { set.wrappedValue.buttons[zone] = $0 })
    }

    var body: some View {
        NavigationSplitView {
            list.navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            VStack(spacing: Theme.gap) {
                ZoneEditor(set: set, zone: $zone, picture: picture)
                // In a small window all names side by side would push the columns out of it.
                ViewThatFits(in: .horizontal) {
                    layouts.pickerStyle(.segmented)
                    layouts.pickerStyle(.menu)
                }
                Text("Click a zone to change it, or drag it onto another to swap them. Drag the handle to resize.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(Theme.gap)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground)
            .navigationTitle("Marking Buttons")
            .navigationSubtitle(set.wrappedValue.name)
            .toolbar { toolbar }
            .inspector(isPresented: $showsInspector) { inspector.inspectorColumnWidth(min: 280, ideal: 320, max: 420) }
        }
        .onAppear {
            before = sets
            listen()
        }
        .onChange(of: set.wrappedValue.layout) { zone = min(zone, set.wrappedValue.buttons.count - 1) }
        .task { await open() }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json], onCompletion: add)
        .fileExporter(isPresented: $isExporting, document: MarkSetFile(set: set.wrappedValue), contentType: .json, defaultFilename: "\(set.wrappedValue.name) marking buttons") {
            if case .failure(let error) = $0 { problem = error.localizedDescription }
        }
        .alert("The Marking Buttons Could Not Be Opened", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }

    private var layouts: some View {
        Picker("Layout", selection: set.layout) {
            ForEach(ZoneLayout.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .labelsHidden().controlSize(.large).fixedSize()
    }

    /// The photo that is on show anyway, or else the newest one.
    private func open() async {
        let desk = model.library.desk.current == nil ? model.desk : model.library.desk
        if let ready = desk.picture { picture = ready; return }
        guard let item = desk.current ?? model.desk.items.first ?? model.library.shelves.first?.items.first else { return }
        picture = await desk.loader.load(item, .screen)
    }

    private func close() { settings.editedMarkSet = nil }

    private func listen() {
        input.wantsScroll = { _ in false }
        input.onKeyUp = { _ in false }
        input.onKey = { event in
            guard event.keyCode == 53 else { return false }
            close()
            return true
        }
        input.start()
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu("Ready-Made Set", systemImage: "wand.and.stars") {
                ForEach(MarkSet.library, id: \.name) { ready in Button(ready.name, systemImage: ready.symbol) { use(ready) } }
            }
            .help("Start from a set that is ready to use")
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Import…", systemImage: "square.and.arrow.down") { isImporting = true }.disabled(sets.count >= MarkSet.most)
                Button("Export \(set.wrappedValue.name)…", systemImage: "square.and.arrow.up") { isExporting = true }
                Divider()
                Button("Go Back to How It Was") { change("Go Back") { $0 = before } }.disabled(sets == before)
                Button("Reset to the First Two") { change("Reset Marking Buttons") { $0 = MarkSet.standard }; settings.editedMarkSet = 0 }
            }
            Toggle("Inspector", systemImage: "sidebar.right", isOn: $showsInspector).help("What the chosen zone does")
            Button("Done", action: close).buttonStyle(.borderedProminent).help("Back to the photos (Esc)")
        }
    }

    // MARK: Buttons

    private var list: some View {
        List(selection: Binding(get: { Int?.some(index) }, set: { if let new = $0 { settings.editedMarkSet = new; zone = 0 } })) {
            Section("Marking Buttons") {
                ForEach(Array(sets.enumerated()), id: \.offset) { index, each in
                    HStack {
                        Label(each.name, systemImage: each.symbol).opacity(each.look.places.isEmpty ? 0.5 : 1)
                        Spacer()
                        KeyCap(key: each.key)
                        Button(each.look.places.isEmpty ? "Show \(each.name)" : "Hide \(each.name)", systemImage: each.look.places.isEmpty ? "eye.slash" : "eye") {
                            change(each.look.places.isEmpty ? "Show Button" : "Hide Button") { $0[index].look.places = each.look.places.isEmpty ? Set(MarkLook.Place.allCases) : [] }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .help(each.look.places.isEmpty ? "Show this button beside the photos" : "Hide this button")
                    }
                    .tag(index)
                    .contextMenu {
                        Button("Duplicate", systemImage: "plus.square.on.square") { insert(each) }.disabled(sets.count >= MarkSet.most)
                        Button("Remove", systemImage: "minus.circle") { remove(index) }.disabled(sets.count == 1)
                    }
                }
                .onMove { from, to in change("Move Marking Button") { $0.move(fromOffsets: from, toOffset: to) } }
            }
        }
        .listStyle(.sidebar)
        .onDeleteCommand { remove(index) }
        .safeAreaInset(edge: .bottom, alignment: .leading) {
            Menu("Add Marking Button", systemImage: "plus") {
                ForEach(MarkSet.library, id: \.name) { ready in Button(ready.name, systemImage: ready.symbol) { insert(ready) } }
            }
            .menuStyle(.button).buttonStyle(.borderless).fixedSize()
            .disabled(sets.count >= MarkSet.most)
            .help(sets.count >= MarkSet.most ? "There is room for \(MarkSet.most) buttons." : "Add another button beside the photos")
            .padding(12)
        }
    }

    private func freeKey(for wanted: String, except index: Int? = nil) -> String {
        let taken = Set(sets.enumerated().filter { $0.offset != index }.map(\.element.key))
        return ([wanted] + Self.freeKeys).first { !taken.contains($0) } ?? wanted
    }

    private func insert(_ ready: MarkSet) {
        guard sets.count < MarkSet.most else { return }
        var new = ready
        new.key = freeKey(for: ready.key)
        change("Add Marking Button") { $0.append(new) }
        settings.editedMarkSet = sets.count - 1
        zone = 0
    }

    private func remove(_ index: Int) {
        guard sets.count > 1 else { return }
        model.desk.stopMarking()
        model.library.desk.stopMarking()
        change("Remove Marking Button") { $0.remove(at: index) }
        settings.editedMarkSet = min(self.index, sets.count - 1)
    }

    /// The name, icon and zones change. The key stays, as another button may use the new one.
    private func use(_ ready: MarkSet) {
        var new = ready
        new.key = set.wrappedValue.key
        set.wrappedValue = new
        zone = 0
    }

    private func add(_ result: Result<URL, Error>) {
        do {
            let file = try result.get()
            let isOpen = file.startAccessingSecurityScopedResource()
            defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
            insert(try JSONDecoder().decode(MarkSet.self, from: Data(contentsOf: file)))
        } catch {
            problem = "Choose a file that was exported from Detent. \(error.localizedDescription)"
        }
    }

    // MARK: Inspector

    private var inspector: some View {
        Form {
            Section("Zone \(min(zone, set.wrappedValue.buttons.count - 1) + 1)") {
                TextField("Name", text: button.label, prompt: Text(automaticName))
                LabeledContent("Icon") { symbolMenu(button.wrappedValue.symbol) { button.wrappedValue.symbol = $0 } }
                TextField("Key", text: Binding(get: { button.wrappedValue.key }, set: setKey))
                if set.wrappedValue.repeatsKey(of: min(zone, set.wrappedValue.buttons.count - 1)) {
                    Label("Another zone has the same key, so only the first one will answer.", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert)
                }
                LabeledContent("Color when on") { swatches }
            }
            ActionList(title: "When Tapped", actions: button.actions)
            ActionList(title: "Press and Hold", actions: button.hold)
            Section("Button Beside the Photos") {
                TextField("Name", text: set.name)
                LabeledContent("Icon") { symbolMenu(set.wrappedValue.symbol) { if let new = $0 { set.wrappedValue.symbol = new } } }
                Picker("Key", selection: set.key) {
                    let taken = Set(sets.enumerated().filter { $0.offset != index }.map(\.element.key))
                    ForEach(([set.wrappedValue.key] + Self.freeKeys).reduced().filter { !taken.contains($0) }, id: \.self) { Text($0).tag($0) }
                }
                ForEach(MarkLook.Place.allCases, id: \.self) { place in
                    Toggle(place == .shooting ? "Show while shooting" : "Show while culling", isOn: Binding(
                        get: { set.wrappedValue.look.places.contains(place) },
                        set: { if $0 { set.wrappedValue.look.places.insert(place) } else { set.wrappedValue.look.places.remove(place) } }))
                }
            }
            Section("Look") {
                Picker("Show", selection: set.look.showing) { ForEach(MarkLook.Showing.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Picker("Labels", selection: set.look.labels) { ForEach(MarkLook.Labels.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Picker("Size", selection: set.look.size) { ForEach(MarkLook.Size.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Slider(value: set.look.outline, in: 0...1) { Text("Outline") }
                Toggle("Tap on the trackpad with each mark", isOn: set.look.taps)
            }
            Section {
            } footer: {
                Text("Marks go on to Lightroom Classic for shoots that use it. Rejecting never deletes a photo.").formFooter()
            }
        }
        .formStyle(.grouped)
    }

    private var automaticName: String {
        var plain = button.wrappedValue
        plain.label = ""
        return plain.title()
    }

    private func setKey(_ text: String) {
        // The newest character counts, so typing over the old key works.
        guard let last = text.uppercased().last(where: { $0.isLetter || $0.isNumber }) else { return }
        button.wrappedValue.key = String(last)
    }

    private func symbolMenu(_ current: String?, _ choose: @escaping (String?) -> Void) -> some View {
        SymbolButton(current: current, choose: choose)
    }

    /// As for tags in the Finder. A second click takes the choice away.
    private var swatches: some View {
        HStack(spacing: 2) {
            ForEach(PhotoMarks.Color.allCases, id: \.self) { color in
                let isOn = button.wrappedValue.tint == color
                Button { button.wrappedValue.tint = isOn ? nil : color } label: {
                    Circle().fill(color.shade).frame(width: 18, height: 18)
                        .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.black) } }
                        .frame(width: 26, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(color.rawValue.capitalized)
                .accessibilityLabel(color.rawValue.capitalized)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        // Their middle in line with the words beside them.
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
    }
}

private extension Array where Element: Hashable {
    /// Without repeats, in the same order.
    func reduced() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}

/// Opens a small grid of icons.
private struct SymbolButton: View {
    let current: String?
    let choose: (String?) -> Void

    @ViewState private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            if let current { Image(systemName: current) } else { Text("Automatic") }
        }
        .popover(isPresented: $isOpen, arrowEdge: .leading) {
            VStack(spacing: 12) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 6), count: 6), spacing: 6) {
                    ForEach(MarkEditor.symbols, id: \.self) { symbol in
                        Toggle(isOn: Binding(get: { current == symbol }, set: { _ in choose(symbol); isOpen = false })) {
                            Image(systemName: symbol).frame(width: 24, height: 24)
                        }
                        .toggleStyle(.button)
                        .accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
                    }
                }
                Button("Automatic") { choose(nil); isOpen = false }
            }
            .padding(16)
        }
    }
}

/// What a press does, step by step.
private struct ActionList: View {
    let title: String
    @Binding var actions: [MarkAction]

    var body: some View {
        Section(title) {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                HStack {
                    ActionSymbol(action: action).frame(width: 22)
                    Text(action.title)
                    Spacer()
                    Button("Move Up", systemImage: "chevron.up") { actions.swapAt(index, index - 1) }.disabled(index == 0)
                    Button("Remove", systemImage: "minus.circle") { actions.remove(at: index) }
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .accessibilityElement(children: .contain)
            }
            Menu("Add Action") {
                ForEach(MarkAction.choices, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.actions, id: \.self) { action in
                            Button(action.title, systemImage: action.symbol) { add(action) }.disabled(actions.contains(action))
                        }
                    }
                }
            }
            .fixedSize()
        }
    }

    /// A photo has one flag, one rating and one color, so a new one takes the place of the old. Going somewhere else comes last.
    private func add(_ action: MarkAction) {
        func isSame(_ other: MarkAction) -> Bool {
            switch (action, other) {
            case (.flag, .flag), (.stars, .stars), (.color, .color): return true
            default: return action.moves && other.moves
            }
        }
        if let index = actions.firstIndex(where: isSame) {
            actions[index] = action
        } else if let end = actions.firstIndex(where: \.moves), !action.moves {
            actions.insert(action, at: end)
        } else {
            actions.append(action)
        }
    }
}

/// The photo with its zones, and a handle where they meet.
private struct ZoneEditor: View {
    @Binding var set: MarkSet
    @Binding var zone: Int
    let picture: Picture?

    @StateObject private var zoom = ZoomState()

    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .topLeading) {
                Theme.photoGround
                PhotoCanvas(picture: picture, full: nil, size: nil, zoom: zoom).allowsHitTesting(false)
                GlassGroup {
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(set.zones.enumerated()), id: \.offset) { index, each in
                            let frame = MarkZones.frame(of: each, in: room.size)
                            self.each(index, each).frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
                        }
                    }
                }
                handle(in: room.size)
            }
            .coordinateSpace(.named("zones"))
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelCorner))
        .accessibilityElement(children: .contain)
    }

    private func each(_ index: Int, _ place: ZoneLayout.Zone) -> some View {
        let button = set.buttons[index], isChosen = zone == index
        // The chosen zone shows what it looks like once its marks are on.
        let marks = isChosen ? button.press(on: PhotoMarks()).marks : PhotoMarks()
        return ZoneOutline(strength: max(set.look.outline, 0.15), isChosen: isChosen)
            .overlay(alignment: place.corner) { MarkLabel(button: button, marks: marks, look: set.look).padding(12) }
            .contentShape(Rectangle())
            .onTapGesture { zone = index }
            .draggable("zone \(index)") { MarkLabel(button: button, marks: PhotoMarks(), look: set.look) }
            .dropDestination(for: String.self) { items, _ in
                guard let from = items.first?.split(separator: " ").last.flatMap({ Int($0) }), set.buttons.indices.contains(from), from != index else { return false }
                set.swap(from, index)
                zone = index
                return true
            }
            .accessibilityElement()
            .accessibilityLabel("Zone \(index + 1), \(button.title())")
            .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { zone = index }
    }

    private func handle(in room: CGSize) -> some View {
        let layout = set.layout
        // For six zones it sits at the edge of the middle column, whose width it changes.
        let x = layout.splitsAcross ? (layout == .sixths ? 0.5 + min(set.splitX, 0.6) / 2 : set.splitX) : 0.5
        let y = layout.splitsDown ? (layout == .strip ? max(set.splitY, 0.5) : set.splitY) : 0.5
        let symbol = layout == .halves ? "arrow.left.and.right" : layout == .strip ? "arrow.up.and.down" : "arrow.up.and.down.and.arrow.left.and.right"
        return Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 44, height: 44)
            .floatingGlass(in: Circle(), isInteractive: true)
            .contentShape(Circle())
            .position(x: x * room.width, y: y * room.height)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("zones")).onChanged { drag in
                func snapped(_ value: Double) -> Double {
                    let value = min(max(value, ZoneLayout.range.lowerBound), ZoneLayout.range.upperBound)
                    return abs(value - 0.5) < 0.02 ? 0.5 : value
                }
                if layout.splitsAcross {
                    let place = drag.location.x / room.width
                    set.splitX = snapped(layout == .sixths ? (place - 0.5) * 2 : place)
                }
                if layout.splitsDown { set.splitY = snapped(drag.location.y / room.height) }
            })
            .onTapGesture(count: 2) { (set.splitX, set.splitY) = (layout == .sixths ? 1.0 / 3 : 0.5, layout == .strip ? 0.75 : 0.5) }
            .help("Drag to resize the zones. Double-click to make them even.")
            .accessibilityLabel("Size of the zones")
            .accessibilityValue("\(Int(set.splitX * 100)) percent across, \(Int(set.splitY * 100)) percent down")
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 0.05 : -0.05
                if layout.splitsAcross { set.splitX = min(max(set.splitX + step, 0.2), 0.8) } else { set.splitY = min(max(set.splitY + step, 0.2), 0.8) }
            }
    }
}

/// One marking button as a file, to give to someone else or to keep.
struct MarkSetFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let set: MarkSet

    init(set: MarkSet) { self.set = set }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        set = try JSONDecoder().decode(MarkSet.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(regularFileWithContents: try encoder.encode(set))
    }
}

/// The Marking pane in Settings. The buttons themselves are set up on a photo, in the main window.
struct MarkingSettings: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        Form {
            Section("Buttons Beside the Photos") {
                ForEach(Array(settings.choices.markSets.enumerated()), id: \.offset) { index, set in
                    LabeledContent {
                        KeyCap(key: set.key)
                        Button("Edit…") {
                            settings.editedMarkSet = index
                            NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil)
                        }
                    } label: {
                        Label(set.name, systemImage: set.symbol)
                        Text(set.buttons.map { $0.title() }.joined(separator: ", ")).lineLimit(1)
                    }
                }
            }
            Section("Culling") { CullOptions(settings: settings, isMenu: false) }
        }
        .formStyle(.grouped)
    }
}
