import AppKit
import CameraSimulator
import Library
import Shoots
import SwiftUI
import Testing
@testable import Clickstop

/// Tab gets to every control of every window, each has a name for VoiceOver, and none is too small for a finger.
/// Not beside the other tests: about 30 windows and VoiceOver's look at them keep the main thread so busy that tests with a camera run out of time.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["WINDOWS"] != nil, "It needs a run of its own: WINDOWS=1 swift test --filter KeyWalkTests")) struct KeyWalkTests {
    /// What VoiceOver finds in a window.
    private struct Control {
        let role: String, name: String, frame: CGRect, isEnabled: Bool
        var words: String { "\(role) \"\(name)\" \(Int(frame.width))x\(Int(frame.height)) at \(Int(frame.minX)),\(Int(frame.minY))" }
    }

    private static let roles: Set<NSAccessibility.Role> = [.button, .checkBox, .radioButton, .popUpButton, .menuButton, .slider, .incrementor, .textField, .textArea, .disclosureTriangle, .colorWell]

    private func controls(in window: NSWindow) -> [Control] {
        var found: [Control] = [], seen = Set<ObjectIdentifier>(), hasDate = false
        func look(_ element: AnyObject) {
            guard seen.insert(ObjectIdentifier(element)).inserted else { return }
            if let role = element.accessibilityRole?() ?? nil, Self.roles.contains(role), let frame = element.accessibilityFrame?(), frame.width > 0 {
                let title = (element.accessibilityTitleUIElement?() ?? nil).flatMap { ($0 as AnyObject).accessibilityValue?() ?? nil }.map { "\($0)" }
                var words: [String?] = [element.accessibilityLabel?() ?? nil, element.accessibilityTitle?() ?? nil]
                words += [title, element.accessibilityPlaceholderValue?() ?? nil]
                let isEnabled = element.isAccessibilityEnabled?() ?? true
                found.append(Control(role: role.rawValue, name: words.compactMap { $0 }.first { !$0.isEmpty } ?? "", frame: window.convertFromScreen(frame), isEnabled: isEnabled))
            }
            if (element.accessibilityRole?() ?? nil)?.rawValue == "AXDateTimeArea" { hasDate = true }
            // Inside of these are parts of the control and no controls.
            if let role = element.accessibilityRole?() ?? nil, [.scrollBar, .incrementor, .slider, .popUpButton].contains(role) || (role == .textField && element is NSControl) { return }
            for child in (element.accessibilityChildren?() ?? nil) ?? [] { look(child as AnyObject) }
        }
        if let content = window.contentView { look(content) }
        // The Mac's own arrows beside a date have no name of their own.
        if hasDate { found.removeAll { $0.role == NSAccessibility.Role.incrementor.rawValue && $0.name.isEmpty } }
        return found
    }

    private func open(_ view: some View, _ size: CGSize? = nil) async throws -> NSWindow {
        // As when VoiceOver starts. Before that, SwiftUI has no names for anything.
        NSApplication.shared.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        let host = NSHostingView(rootView: view.walksByKeys())
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size ?? host.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // The Mac's own controls take the focus only on screen. Nobody should see it there.
        (window.alphaValue, window.ignoresMouseEvents) = (0, true)
        window.orderBack(nil)
        // Beside all the other tests, some parts take long to come. It is ready once nothing new comes.
        var before = -1, same = 0, empty = 0
        for _ in 0..<60 where same < 3 {
            try await Task.sleep(for: .milliseconds(120))
            host.layoutSubtreeIfNeeded()
            let now = controls(in: window).count + KeyWalk.stops(in: window).count
            same = now == before && now > 0 ? same + 1 : 0
            before = now
            // Some have nothing to press.
            empty += now == 0 ? 1 : 0
            if empty > 12 { break }
        }
        return window
    }

    /// Everything that is wrong with a window.
    private func faults(_ name: String, _ window: NSWindow, enough: Int, without: NSAccessibility.Role?) -> [String] {
        defer { window.orderOut(nil) }
        let stops = KeyWalk.stops(in: window), places = stops.map { $0.convert($0.bounds, to: nil) }
        // The others of a group are reached with the arrows.
        var spots: [KeyStop.Spot] = []
        func collect(_ view: NSView) { if let spot = view as? KeyStop.Spot { spots.append(spot) }; view.subviews.forEach(collect) }
        window.contentView.map(collect)
        let reached = places + spots.filter { $0.group != nil }.map { $0.convert($0.bounds, to: nil) }
        let controls = controls(in: window)
        // The words at both ends of a slider are buttons for the Mac, and do no more than the arrow keys.
        let sliders = controls.filter { $0.role == NSAccessibility.Role.slider.rawValue }.map { $0.frame.insetBy(dx: -30, dy: 0) }
        func isEnd(_ control: Control) -> Bool { control.role == NSAccessibility.Role.button.rawValue && control.frame.height < 16 && sliders.contains { $0.intersects(control.frame) } }
        var faults = controls.count < enough || stops.count < min(enough, 1) ? ["\(name): only \(controls.count) controls and \(stops.count) stops"] : []
        for control in controls {
            let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
            if control.isEnabled, control.role != without?.rawValue, !isEnd(control), !reached.contains(where: { $0.insetBy(dx: -6, dy: -6).contains(middle) || control.frame.contains(CGPoint(x: $0.midX, y: $0.midY)) }) { faults.append("\(name): Tab does not reach \(control.words)") }
            if control.name.isEmpty { faults.append("\(name): no name on \(control.words)") }
        }
        for spot in spots where min(TouchReach().path(in: spot.bounds).boundingRect.width, TouchReach().path(in: spot.bounds).boundingRect.height) < 20 { faults.append("\(name): small, \(Int(spot.bounds.width))x\(Int(spot.bounds.height)) at \(Int(spot.convert(spot.bounds, to: nil).minX)),\(Int(spot.convert(spot.bounds, to: nil).minY))") }
        // Tab goes through all of them once and comes back to the first.
        window.makeFirstResponder(nil)
        var way: [NSView] = []
        for _ in stops {
            if !KeyWalk.shared.go(1, in: window) { faults.append("\(name): Tab stops after \(way.count) of \(stops.count)"); break }
            if let holder = KeyWalk.holder(in: window) { way.append(holder) }
        }
        if Set(way.map(ObjectIdentifier.init)).count != stops.count { faults.append("\(name): Tab reaches \(Set(way.map(ObjectIdentifier.init)).count) of \(stops.count)") }
        report("\(name): \(controls.count) controls, \(stops.count) stops\n" + stops.map { view in "      \(String(describing: type(of: view)).prefix(50)) \(view.convert(view.bounds, to: nil).integral)" }.joined(separator: "\n"))
        faults.forEach { report("  FAULT \($0)") }
        return faults
    }

    private func report(_ words: String) {
        guard let path = ProcessInfo.processInfo.environment["WALK_REPORT"] else { return }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        guard let file = FileHandle(forWritingAtPath: path) else { return }
        file.seekToEndOfFile()
        file.write(Data((words + "\n").utf8))
        try? file.close()
    }

    private func check(_ name: String, _ view: some View, _ size: CGSize? = nil, enough: Int = 1, without: NSAccessibility.Role? = nil) async throws {
        let faults = faults(name, try await open(view, size), enough: enough, without: without)
        #expect(faults.isEmpty, "\(faults.joined(separator: "\n"))")
    }

    private func connected() async throws -> ShootingModel {
        let model = ShootingModel(), picture = DemoPicture.jpeg(width: 1600, phase: 0)
        model.startDemo(with: SimulatedCamera(photo: picture, frame: picture))
        for _ in 0..<500 where model.camera.choices[.quality] == nil { try await Task.sleep(for: .milliseconds(20)) }
        try #require(model.isConnected)
        return model
    }

    // MARK: The windows

    @Test(arguments: ["Appearance", "Layout", "Files", "Marking", "Shortcuts", "Setups", "Suggestions", "Automation", "Lightroom", "Camera"])
    func settings(pane: String) async throws {
        Storage.defaults.set(pane, forKey: "settingsPane")
        defer { Storage.defaults.removeObject(forKey: "settingsPane") }
        let model = ShootingModel(), settings = ScreenSettings()
        settings.choices.showsAllControls = true
        try await check("Settings \(pane)", SettingsView(model: model, settings: settings, events: AutomationEvents(model)), enough: pane == "Camera" ? 0 : 1)
    }

    @Test func helpAndLists() async throws {
        let model = ShootingModel(), settings = ScreenSettings(), size = CGSize(width: 1000, height: 1400)
        for page in [HelpDesk.Page.start, .practice, .article("automation")] {
            settings.help.go(to: page)
            try await check("Help \(page)", HelpWindow(help: settings.help, settings: settings), size)
        }
        try await check("Keyboard Shortcuts", ShortcutList(model: model, settings: settings), CGSize(width: 600, height: 700))
        try await check("Activity Log", ActivityView(log: model.log) { "" }, CGSize(width: 760, height: 520), enough: 0)
        try await check("Phone Remote", PhoneRemoteView(remote: model.phone))
        try await check("Wi-Fi", WirelessView(wireless: model.wireless))
        // Without looking for a trial, because the tests of that keep it in the same place.
        let purchases = Purchases(shop: try #require(PretendShop("new")), holdsDemo: true, now: { Date() })
        await purchases.askPrice()
        try await check("Trial and Purchase", OfferView(purchases: purchases).frame(width: 520), enough: 2)
        try await check("Connect a Camera", ConnectionHelp(model: model, help: settings.help), CGSize(width: 800, height: 700))
    }

    @Test func sheets() async throws {
        let model = ShootingModel(), settings = ScreenSettings()
        Storage.defaults.set(true, forKey: "showsShootOptions")
        defer { Storage.defaults.removeObject(forKey: "showsShootOptions") }
        try await check("New Shoot", NewShootView(model: model, help: settings.help), CGSize(width: 480, height: 1100))
        var moves = FolderMoves(root: FileManager.default.temporaryDirectory)
        moves.items = [.init(folder: URL(fileURLWithPath: "/shoot/Pears"), day: Date(), name: "Pears", photos: 12)]
        try await check("Move Folder", MoveFolderView(moves: moves, library: model.library))
        let item = CullItem(PhotoRecord(id: URL(fileURLWithPath: "/shoot/P1"), files: [], size: 1, modified: Date(), facts: PhotoFacts())) { _ in nil }
        // Its menus belong to the row above them, which goes through all three.
        try await check("Export", ExportSheet(model: model, request: ExportRequest(photos: [item])), without: .popUpButton)
        try await check("Client Preview", ClientPreviewSheet(item: item, loader: model.desk.loader, folder: FileManager.default.temporaryDirectory), CGSize(width: 900, height: 620))
    }

    @Test func panels() async throws {
        let model = try await connected(), settings = ScreenSettings(), shoots = ShootBook()
        shoots.keepsNothing = true
        shoots.start(Shoot(name: "Pears", root: FileManager.default.temporaryDirectory))
        try await check("Shoot and Sets", ShootMenu(model: model, shoots: shoots, lightroom: model.lightroom, codes: model.codes))
        try await check("Client", ClientPanel(model: model, client: model.client))
        try await check("Camera", CameraDetails(model: model, lightroom: model.lightroom, copies: model.copies, space: model.space, importer: model.importer, sends: true), enough: 0)
        try await check("Camera Settings", CameraSettingsPanel(model: model, neutral: model.neutral) {}, CGSize(width: 420, height: 1500))
        try await check("File Format", FormatGrid(model: model).frame(width: 348))
        try await check("Series", SeriesPanel(model: model, series: model.series))
        try await check("On Set", OnSetPanel(model: model, onSet: model.onSet, voice: model.voice, marks: model.marks))
        try await check("Night Mode", NightPanel(night: settings.night))
        try await check("Grid Lines", OverlayInspector(model: model, settings: settings), CGSize(width: 310, height: 1500))
    }

    @Test func placesOfTheMainWindow() async throws {
        let model = ShootingModel(), settings = ScreenSettings(), input = InputMonitor(), size = CGSize(width: 1500, height: 1400)
        try await check("Library", LibraryView(model: model, library: model.library, settings: settings, choice: model.library.choice, input: input), size)
        try await check("Import", ImportView(importer: model.importer, settings: settings, input: input), size)
        settings.editedMarkSet = 0
        try await check("Marking Buttons", MarkEditor(model: model, settings: settings, input: input), size)
    }

    /// A stack seen as one photo, with its bar and its card.
    @Test func combinedPreview() async throws {
        let marks = MarkBook(file: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")), desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        let picture = DemoPicture.jpeg(width: 800, phase: 0), source = try #require(CGImageSourceCreateWithData(picture as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        desk.fill((0..<3).map { index in
            var facts = PhotoFacts()
            (facts.taken, facts.width, facts.height) = (Date(timeIntervalSince1970: 1_797_984_000 + Double(index)), image.width, image.height)
            return CullItem(PhotoRecord(id: URL(fileURLWithPath: "/shoot/S\(index)"), files: [], size: 1, modified: Date(), facts: facts)) { _ in image }
        })
        desk.show(at: 0)
        desk.combine(desk.items, as: .stack)
        let preview = try #require(desk.combined)
        for _ in 0..<500 where !preview.isDone { try await Task.sleep(for: .milliseconds(20)) }
        try #require(preview.isDone)
        // HDR or stack, map, save and done.
        try await check("Combined Preview", CombinedBar(desk: desk, preview: preview), enough: 4)
        try await check("Combined Preview Card", CombinedCard(preview: preview).frame(width: 260), enough: 0)
    }

    // MARK: Keys

    @Test func placesAreReadLineByLineAndColumnByColumn() {
        func place(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 40, _ height: CGFloat = 20, _ inside: [WalkPlace<String>] = []) -> WalkPlace<String> { WalkPlace(CGRect(x: x, y: y, width: width, height: height), [name], inside) }
        #expect(WalkPlace.inOrder([place("D", 60, 0), place("B", 60, 50), place("C", 0, 3), place("A", 0, 50)]) == ["A", "B", "C", "D"])
        // A list beside two lines comes before them, with all that is in it.
        #expect(WalkPlace.inOrder([place("B", 100, 50), place("C", 100, 0), place("List", 0, 0, 80, 70, [place("2", 0, 0), place("1", 0, 50)])]) == ["List", "1", "2", "B", "C"])
    }

    @Test func arrowsGoToTheNextOne() {
        // Two rows of three, from the top left, and one that stands alone below them.
        let places = [60, 30].flatMap { y in [0, 50, 100].map { CGRect(x: $0, y: y, width: 40, height: 20) } } + [CGRect(x: 0, y: 0, width: 140, height: 20)]
        func next(_ arrow: KeyArrow, from index: Int) -> Int? {
            var others = Array(places.enumerated())
            others.remove(at: index)
            return arrow.nearest(to: places[index], in: others.map(\.element)).map { others[$0].offset }
        }
        #expect(next(.right, from: 0) == 1 && next(.left, from: 1) == 0)
        #expect(next(.down, from: 1) == 4 && next(.up, from: 4) == 1)
        #expect(next(.right, from: 2) == 3 && next(.left, from: 3) == 2, "On in the next row, as in a text")
        #expect(next(.down, from: 5) == 6 && next(.up, from: 0) == nil && next(.left, from: 0) == nil)
    }

    private struct Cards: View {
        @ObservedObject var chosen: Chosen
        var body: some View {
            VStack {
                HStack { ForEach(0..<3) { index in Button("Card \(index)") { chosen.card = index }.buttonStyle(.keyed(.plain)).keyChoice("cards", isChosen: chosen.card == index) } }
                Button("Off") { chosen.presses += 100 }.disabled(true)
                Button("Go") { chosen.presses += 1 }
            }
            .padding()
        }
    }
    private final class Chosen: ObservableObject { @Published var card = 1; @Published var presses = 0 }

    private func press(_ code: UInt16, _ characters: String, in window: NSWindow) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                  characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        if !KeyWalk.shared.handle(event, in: window) { window.firstResponder?.keyDown(with: event) }
    }

    /// A small button can be pressed a little beside it, and not farther away.
    @Test func smallButtonsAreLargerForAFinger() async throws {
        let chosen = Chosen()
        let window = try await open(Button { chosen.presses += 1 } label: { Color.red.frame(width: 14, height: 14) }.buttonStyle(.keyed(.plain)).padding(40))
        let content = try #require(window.contentView), middle = NSPoint(x: content.bounds.midX, y: content.bounds.midY)
        // Straight to what lies there, because a window behind others keeps the first click to itself.
        func click(beside x: CGFloat) throws {
            let place = NSPoint(x: middle.x + x, y: middle.y)
            let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: content.convert(place, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            content.hitTest(content.superview?.convert(place, from: content) ?? place)?.mouseUp(with: event)
        }
        try click(beside: 9)
        #expect(chosen.presses == 1)
        try click(beside: 20)
        #expect(chosen.presses == 1)
        window.orderOut(nil)
    }

    @Test func arrowsChooseAndSpacePresses() async throws {
        let chosen = Chosen(), window = try await open(Cards(chosen: chosen))
        #expect(KeyWalk.stops(in: window).count == 2, "The cards are one stop, and what is off is none")
        try press(48, "\t", in: window)
        try press(124, "\u{F703}", in: window)
        #expect(chosen.card == 2)
        try await Task.sleep(for: .milliseconds(100))
        try press(48, "\t", in: window)
        try press(49, " ", in: window)
        #expect(chosen.presses == 1 && chosen.card == 2)
        try press(48, "\t", in: window)
        try await Task.sleep(for: .milliseconds(100))
        try press(123, "\u{F702}", in: window)
        #expect(chosen.card == 1, "Tab came back to the chosen card")
    }
}
