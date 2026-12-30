import AppKit
import Shoots
import SwiftUI
import UniformTypeIdentifiers
import Words

/// Sets up the marking buttons on a real photo, much larger than in the filmstrip: choose a zone, and change what it does.
struct MarkEditor: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let input: InputMonitor

    @ViewState private var zone = 0
    @ViewState private var picture: Picture?
    @ViewState private var item: CullItem?
    @ViewState private var isExporting = false
    @ViewState private var problem: (title: String, text: String)?
    /// What it was like before, for Reset.
    @ViewState private var before: [MarkSet] = []
    /// What the last change here made of the buttons. Anything else came from Undo.
    @ViewState private var latest: [MarkSet] = []
    @ViewState private var showsInspector = true

    static let symbols = ["star", "tag", "flag", "bolt", "person.2", "heart", "checkmark.seal", "eye", "square.stack.3d.down.right",
                          "circle.grid.2x2", "square.grid.2x2", "hand.thumbsup", "hand.thumbsdown", "bookmark", "paintpalette", "tray.full",
                          "star.leadinghalf.filled", "xmark", "checkmark", "questionmark", "photo.stack", "sparkles", "person", "camera", "crown", "scissors",
                          "camera.aperture", "wand.and.stars", "face.smiling", "paperplane"]

    private var sets: [MarkSet] { settings.choices.markSets }
    private var index: Int { min(settings.editedMarkSet ?? 0, sets.count - 1) }
    /// Stays with its button, so that what is typed never ends up in the next one.
    private var set: Binding<MarkSet> {
        let index = index
        return Binding(get: { sets[min(index, sets.count - 1)] }, set: { new in
            // A text field also writes what is there already, as soon as it is clicked.
            guard sets.indices.contains(index), new != sets[index] else { return }
            let (name, goesOn) = new.change(from: sets[index])
            change(name, goesOn: goesOn) { $0[index] = new }
        })
    }
    private func change(_ name: String, goesOn: Bool = false, _ body: (inout [MarkSet]) -> Void) {
        settings.change(name, isStep: !goesOn) { body(&$0.markSets) }
        latest = sets
        if !goesOn { stopTyping() }
    }
    /// With the cursor still in a name, Command-Z would take back letters and not the last change.
    private func stopTyping() {
        Task { if let window = input.window, window.firstResponder is NSText { window.makeFirstResponder(nil) } }
    }
    private var button: Binding<MarkButton> {
        let set = set, zone = min(zone, set.wrappedValue.buttons.count - 1)
        return Binding(get: { set.wrappedValue.buttons[zone] }, set: { set.wrappedValue.buttons[zone] = $0 })
    }

    var body: some View {
        SidebarSplit(.marks) {
            list
        } content: {
            VStack(spacing: Theme.gap) {
                // The shape of a photo in the filmstrip.
                ZoneEditor(set: set, zone: $zone, picture: picture).aspectRatio(1.5, contentMode: .fit).frame(maxHeight: .infinity)
                HStack(spacing: 20) {
                    sample
                    VStack(alignment: .leading, spacing: 8) {
                        // In a small window all names side by side would push the columns out of it.
                        ViewThatFits(in: .horizontal) {
                            layouts.pickerStyle(.segmented)
                            layouts.pickerStyle(.menu)
                        }
                        Text("Click a zone to change it, or drag it onto another to swap them. Drag the handle to resize.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(Theme.gap)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground)
        }
        .navigationTitle("Marking Buttons")
        .navigationSubtitle(set.wrappedValue.name)
        .toolbar { toolbar }
        .inspector(isPresented: $showsInspector) { inspector.matchedPane(Theme.panel).inspectorColumnWidth(min: 280, ideal: 320, max: 420) }
        .onAppear {
            (before, latest) = (sets, sets)
            listen()
        }
        .onChange(of: set.wrappedValue.layout) { zone = min(zone, set.wrappedValue.buttons.count - 1) }
        .onChange(of: sets) { old, new in if new != latest { show(from: old, to: new) } }
        // Undo can reach back to a mark or a drawing from before. What it changes should be seen.
        .onReceive(model.marks.undone) { close() }
        .task { await open() }
        .fileExporter(isPresented: $isExporting, document: MarkSetFile(set: set.wrappedValue), contentType: .json, defaultFilename: loc("\(set.wrappedValue.name) marking buttons")) {
            if case .failure(let error) = $0 { problem = (loc("The Marking Button Could Not Be Exported"), error.localizedDescription) }
        }
        .alert(problem?.title ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem?.text ?? "") }
    }

    /// As large as in a filmstrip of the usual height, where names may not fit.
    private var sample: some View {
        let photo = CGRect(x: 0, y: 0, width: 147, height: 98), set = set.wrappedValue.fitted(to: photo.width)
        let size = MarkZones.place(on: photo, in: CGSize(width: 320, height: 110), for: set.zones).size
        return VStack(spacing: 4) {
            ZoneSample(set: set, item: item, loader: model.desk.loader).frame(width: size.width, height: size.height)
            Text("In the filmstrip").font(Theme.text(11)).foregroundStyle(.secondary)
        }
    }

    private var layouts: some View {
        Picker("Layout", selection: set.layout) {
            ForEach(ZoneLayout.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
        }
        .labelsHidden().controlSize(.large).fixedSize()
    }

    /// The photo that is on show anyway, or else the newest one.
    private func open() async {
        let desk = model.library.desk.current == nil ? model.desk : model.library.desk
        item = desk.current ?? model.desk.items.first ?? model.library.shelves.first?.items.first
        if item == nil { item = await model.library.newest() }
        if let ready = desk.picture { picture = ready } else if let item { picture = await desk.loader.load(item, .screen) }
    }

    /// Goes to the button and the zone that Undo or Redo has changed.
    private func show(from old: [MarkSet], to new: [MarkSet]) {
        latest = new
        guard old.count == new.count, let place = new.indices.first(where: { new[$0] != old[$0] }) else { return }
        if place != index { settings.editedMarkSet = place }
        if let changed = new[place].buttons.indices.first(where: { !old[place].buttons.indices.contains($0) || new[place].buttons[$0] != old[place].buttons[$0] }) { zone = changed }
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
        MarkItem()
        ToolbarItem(placement: .navigation) { SidebarButton(.marks) }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu("Ready-Made Set", systemImage: "wand.and.stars") {
                ForEach(MarkSet.library, id: \.name) { ready in Button(ready.name, systemImage: ready.symbol) { use(ready) } }
            }
            .help("Start from a set that is ready to use")
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Import…", systemImage: "square.and.arrow.down") { importFile() }.disabled(sets.count >= MarkSet.most)
                Button(loc("Export \(set.wrappedValue.name)…"), systemImage: "square.and.arrow.up") { isExporting = true }
                Divider()
                Button("Go Back to How It Was") { change(loc("Go Back")) { $0 = before } }.disabled(sets == before)
                Button("Reset to the First Two") { change(loc("Reset Marking Buttons")) { $0 = MarkSet.standard }; settings.editedMarkSet = 0 }
            }
            Button(showsInspector ? loc("Hide Inspector") : loc("Show Inspector"), systemImage: "sidebar.right") { showsInspector.toggle() }.help("What the chosen zone does")
            Button(action: close) { Text("Done").toolbarWords() }.prominentInToolbar().help("Back to the photos (Esc)")
        }
    }

    // MARK: Buttons

    private var list: some View {
        List(selection: Binding(get: { Int?.some(index) }, set: { if let new = $0 { settings.editedMarkSet = new; zone = 0 } })) {
            Section("Marking Buttons") {
                ForEach(Array(sets.enumerated()), id: \.offset) { index, each in
                    HStack {
                        // The list would leave the name bold when another button is chosen.
                        Label { Text(each.name).fontWeight(index == self.index ? .semibold : .regular) } icon: { Image(systemName: each.symbol) }
                            .opacity(each.look.places.isEmpty ? 0.5 : 1)
                        Spacer()
                        KeyCap(key: each.key)
                        Button(each.look.places.isEmpty ? loc("Show \(each.name)") : loc("Hide \(each.name)"), systemImage: each.look.places.isEmpty ? "eye.slash" : "eye") {
                            change(each.look.places.isEmpty ? loc("Show Button") : loc("Hide Button")) { $0[index].look.places = each.look.places.isEmpty ? Set(MarkLook.Place.allCases) : [] }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.keyed(.borderless))
                        .help(each.look.places.isEmpty ? loc("Show this button beside the photos") : loc("Hide this button"))
                    }
                    .tag(index)
                    .contextMenu {
                        Button("Duplicate", systemImage: "plus.square.on.square") { insert(each) }.disabled(sets.count >= MarkSet.most)
                        Button("Remove", systemImage: "minus.circle") { remove(index) }.disabled(sets.count == 1)
                    }
                }
                .onMove { from, to in
                    var order = Array(sets.indices)
                    order.move(fromOffsets: from, toOffset: to)
                    let chosen = order.firstIndex(of: index)
                    stopMarking()
                    change(loc("Move Marking Button")) { $0.move(fromOffsets: from, toOffset: to) }
                    settings.editedMarkSet = chosen
                }
            }
        }
        .listStyle(.sidebar)
        .disclosureGroupStyle(.automatic)
        .onDeleteCommand { remove(index) }
        .safeAreaInset(edge: .bottom, alignment: .leading) {
            Menu("Add Marking Button", systemImage: "plus") {
                ForEach(MarkSet.library, id: \.name) { ready in Button(ready.name, systemImage: ready.symbol) { insert(ready) } }
            }
            .menuStyle(.button).buttonStyle(.bordered).fixedSize()
            .disabled(sets.count >= MarkSet.most)
            .help(sets.count >= MarkSet.most ? loc("There is room for \(MarkSet.most) buttons.") : loc("Add another button beside the photos"))
            .padding(12)
        }
    }

    private func freeKey(for wanted: String, except index: Int? = nil) -> String {
        // A file from somewhere else may ask for a key that does something else here.
        let free = settings.freeMarkingKeys(for: index)
        return free.contains(wanted) ? wanted : free.first ?? wanted
    }

    private func insert(_ ready: MarkSet) {
        guard sets.count < MarkSet.most else { return }
        var new = ready
        new.key = freeKey(for: ready.key)
        change(loc("Add Marking Button")) { $0.append(new) }
        settings.editedMarkSet = sets.count - 1
        zone = 0
    }

    private func remove(_ index: Int) {
        guard sets.count > 1 else { return }
        stopMarking()
        change(loc("Remove Marking Button")) { $0.remove(at: index) }
        settings.editedMarkSet = min(self.index, sets.count - 1)
    }

    /// The zones on the photo belong to a place in the list, which is about to change.
    private func stopMarking() {
        model.desk.stopMarking()
        model.library.desk.stopMarking()
    }

    /// The name, icon and zones change. The key stays, as another button may use the new one.
    private func use(_ ready: MarkSet) {
        var new = ready
        let index = index
        new.key = sets[index].key
        change(loc("Use \(ready.name)")) { $0[index] = new }
        zone = 0
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = loc("Import")
        panel.message = loc("Choose a marking button that was exported from Clickstop.")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            var new = try JSONDecoder().decode(MarkSet.self, from: Data(contentsOf: file))
            // An icon that this Mac does not have would leave an empty place.
            func exists(_ symbol: String) -> Bool { NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil }
            if !exists(new.symbol) { new.symbol = "tag" }
            for place in new.buttons.indices { if let symbol = new.buttons[place].symbol, !exists(symbol) { new.buttons[place].symbol = nil } }
            insert(new)
        } catch {
            problem = (loc("The Marking Button Could Not Be Imported"), loc("\(file.lastPathComponent) was not exported from Clickstop."))
        }
    }

    // MARK: Inspector

    private var inspector: some View {
        let button = button, set = set, index = index
        return Form {
            Section(loc("Zone \(min(zone, set.wrappedValue.buttons.count - 1) + 1)")) {
                TextField("Name", text: button.label, prompt: Text(automaticName)).id("name \(index) \(zone)")
                LabeledContent("Icon") { SymbolButton(current: button.wrappedValue.symbol, hasAutomatic: true) { button.wrappedValue.symbol = $0 } }
                TextField("Key", text: Binding(get: { button.wrappedValue.key }, set: { setKey($0, of: button) })).id("key \(index) \(zone)")
                if set.wrappedValue.repeatsKey(of: min(zone, set.wrappedValue.buttons.count - 1)) {
                    Label("Another zone has the same key, so only the first one will answer.", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert)
                } else if let other = sets.first(where: { $0.key == button.wrappedValue.key }) {
                    Label(loc("\(other.key) also shows and hides \(other.name). While the zones are up, it will mark."), systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert)
                }
                LabeledContent("Color when on") { swatches }
            }
            ActionList(title: loc("When Tapped"), actions: button.actions)
            ActionList(title: loc("Press and Hold"), actions: button.hold)
            Section("Button Beside the Photos") {
                TextField("Name", text: set.name).id("name \(index)")
                LabeledContent("Icon") { SymbolButton(current: set.wrappedValue.symbol, hasAutomatic: false) { if let new = $0 { set.wrappedValue.symbol = new } } }
                Picker("Key", selection: set.key) {
                    ForEach(([set.wrappedValue.key] + settings.freeMarkingKeys(for: index)).reduced(), id: \.self) { Text($0).tag($0) }
                }
                ForEach(MarkLook.Place.allCases, id: \.self) { place in
                    Toggle(place == .shooting ? loc("Show while shooting") : loc("Show while culling"), isOn: Binding(
                        get: { set.wrappedValue.look.places.contains(place) },
                        set: { if $0 { set.wrappedValue.look.places.insert(place) } else { set.wrappedValue.look.places.remove(place) } }))
                }
            }
            Section("Look") {
                Picker("Show", selection: set.look.showing) { ForEach(MarkLook.Showing.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
                Picker("Labels", selection: set.look.labels) { ForEach(MarkLook.Labels.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
                Picker("Size", selection: set.look.size) { ForEach(MarkLook.Size.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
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

    /// The new character counts, whether it was typed before or after the old one.
    private func setKey(_ text: String, of button: Binding<MarkButton>) {
        var new = text.uppercased()
        if let old = new.range(of: button.wrappedValue.key) { new.removeSubrange(old) }
        guard let last = new.last(where: { $0.isLetter || $0.isNumber }) else { return }
        button.wrappedValue.key = String(last)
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
                .buttonStyle(.keyed(.plain))
                .keyChoice("color", isChosen: isOn, follows: false)
                .help(loc(key: color.rawValue.capitalized))
                .accessibilityLabel(loc(key: color.rawValue.capitalized))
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
    /// Whether the icon can follow what the zone does.
    let hasAutomatic: Bool
    let choose: (String?) -> Void

    @ViewState private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            if let current { Image(systemName: current) } else { Text("Automatic") }
        }
        .matchedPopover(isPresented: $isOpen, arrowEdge: .leading) {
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
                if hasAutomatic { Button("Automatic") { choose(nil); isOpen = false }.disabled(current == nil) }
            }
            .frame(width: 246)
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
                    if actions.count > 1 {
                        Button("Move Up", systemImage: "chevron.up") { actions.swapAt(index, index - 1) }.dimmed(index == 0).help("Do this earlier")
                    }
                    Button("Remove", systemImage: "minus.circle") { actions.remove(at: index) }
                }
                .labelStyle(.iconOnly).buttonStyle(.keyed(.borderless))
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
            case (.flag, .flag), (.flag, .stepFlag), (.stepFlag, .flag), (.stepFlag, .stepFlag): return true
            case (.stars, .stars), (.stars, .stepStars), (.stepStars, .stars), (.stepStars, .stepStars): return true
            case (.color, .color), (.color, .stepColor), (.stepColor, .color), (.stepColor, .stepColor): return true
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
            .pressedByKeys(corner: 10) { zone = index }
            .keyChoice("zone", isChosen: isChosen)
            .draggable("zone \(index)") { MarkLabel(button: button, marks: PhotoMarks(), look: set.look) }
            .dropDestination(for: String.self) { items, _ in
                guard let from = items.first?.split(separator: " ").last.flatMap({ Int($0) }), set.buttons.indices.contains(from), from != index else { return false }
                set.swap(from, index)
                zone = index
                return true
            }
            .accessibilityElement()
            .accessibilityLabel(loc("Zone \(index + 1), \(button.title())"))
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
            .pressedByKeys(corner: 22) { arrow, _ in
                let step = 0.05 * Double(arrow == .up || arrow == .left ? -1 : 1)
                if arrow == .left || arrow == .right {
                    if layout.splitsAcross { set.splitX = min(max(set.splitX + step, 0.2), 0.8) }
                } else if layout.splitsDown {
                    set.splitY = min(max(set.splitY + step, 0.2), 0.8)
                }
                return true
            } press: { (set.splitX, set.splitY) = layout.evenSplit }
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
            .onTapGesture(count: 2) { (set.splitX, set.splitY) = layout.evenSplit }
            .help("Drag to resize the zones, or use the arrow keys. Double-click to make them even.")
            .accessibilityLabel("Size of the zones")
            .accessibilityValue(loc("\(Int(set.splitX * 100)) percent across, \(Int(set.splitY * 100)) percent down"))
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
                        Label {
                            Text(set.name)
                            Text(set.buttons.map { $0.title() }.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        } icon: {
                            // Some icons are wider than others, and the names should still line up.
                            Image(systemName: set.symbol).frame(width: 24)
                        }
                    }
                }
            }
            Section("Culling") { CullOptions(settings: settings, isMenu: false) }
            Section("Warnings on Photos") { ToneLimitRows(settings: settings) }
        }
        .formStyle(.grouped)
    }
}
