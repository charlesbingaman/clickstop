import Cameras
import Shortcuts
import SwiftUI
import Words

/// The name of the shoot, and below it the set and the next photo, or for a moment what the microphone heard.
struct ShootTitle: ViewModifier {
    @ObservedObject var model: ShootingModel
    @ObservedObject var shoots: ShootBook
    @ObservedObject var voice: VoiceControl
    @ObservedObject var purchases: Purchases
    let room: Int

    func body(content: Content) -> some View {
        content.modifier(WindowTitle(title: purchases.isBasic ? loc("Clickstop") : shoots.current?.title ?? loc("No Shoot"),
                                     subtitle: purchases.isBasic ? loc("Photos stay on the card") : voice.line(room: room) ?? Self.subtitle(set: shoots.current?.setTitle ?? "", next: model.nextName, room: room)))
    }

    /// Only told when the words change. With the title, the whole toolbar is laid out anew.
    private struct WindowTitle: ViewModifier {
        let title: String, subtitle: String

        func body(content: Content) -> some View { content.navigationTitle(title).navigationSubtitle(subtitle) }
    }

    /// The set and the next photo. The end of the name is what changes from photo to photo, so a narrow window cuts its start.
    static func subtitle(set: String, next: String, room: Int) -> String {
        func cut(_ text: String, to length: Int) -> String { text.count > length ? String(text.prefix(length - 1)) + "…" : text }
        let label = loc("Next: "), shortest = min(next.count, 10)
        let forSet = room - label.count - shortest - 2
        let set = forSet < 4 ? "" : cut(set, to: forSet)
        let left = max(room - label.count - (set.isEmpty ? 0 : set.count + 2), shortest)
        return (set.isEmpty ? "" : set + "  ") + label + (next.count > left ? "…" + next.suffix(left - 1) : next)
    }
}

/// The toolbar while shooting. It watches nothing itself, only each button does: a toolbar that is described anew lays out all of
/// its buttons, and that would hold up the glass in the switches, which slides just when something has changed.
struct ShootBar: ViewModifier {
    let model: ShootingModel
    let settings: ScreenSettings
    /// The camera's name leaves the toolbar first, so that no button has to.
    let isNarrow: Bool
    /// Whether only what every photo needs is on screen.
    let isSimple: Bool
    /// Whether the way back to that belongs into the toolbar with everything in it.
    let offersSimple: Bool

    /// Each has a name of its own, so that both keep what was changed in Customize Toolbar.
    @ViewBuilder func body(content: Content) -> some View {
        if isSimple { content.toolbar(id: "simple") { simple } } else { content.toolbar(id: "shooting") { toolbar } }
    }

    private func premium<Content: View>(_ title: String, _ symbol: String, @ViewBuilder _ content: @escaping () -> Content) -> PremiumGate<Content> {
        PremiumGate(purchases: model.purchases, title: title, symbol: symbol, content: content)
    }

    @ToolbarContentBuilder private var simple: some CustomizableToolbarContent {
        placeItems
        middle
        if #available(macOS 26, *) { ToolbarSpacer(.flexible, placement: .primaryAction) }
        ToolbarItem(id: "camera", placement: .primaryAction) { CameraButton(model: model, isShort: isNarrow) }
        ToolbarItem(id: "image", placement: .primaryAction) { CameraSettingsButton(model: model) }
        // It holds the panels of the buttons that are missing here, and is the way back to them, so it cannot be taken away.
        ToolbarItem(id: "controls", placement: .primaryAction) { ControlsButton(settings: settings).background { MissingPanels(model: model) } }
            .customizationBehavior(.disabled)
    }

    @ToolbarContentBuilder private var toolbar: some CustomizableToolbarContent {
        placeItems
        middle
        // Keeps the last two at the window's right edge.
        if #available(macOS 26, *) { ToolbarSpacer(.flexible, placement: .primaryAction) }
        ToolbarItem(id: "client", placement: .primaryAction) { premium(loc("Client"), "person.2") { ClientButton(model: model, client: model.client) } }
        ToolbarItem(id: "setups", placement: .primaryAction) {
            premium(loc("Setups"), "bookmark") {
                Menu("Setups", systemImage: "bookmark") { SetupItems(model: model, settings: settings) }
                    .help("Bring back saved camera settings, grid lines, layout and how files are kept")
            }
        }
        ToolbarItem(id: "camera", placement: .primaryAction) { CameraButton(model: model, isShort: isNarrow) }
        ToolbarItem(id: "image", placement: .primaryAction) { CameraSettingsButton(model: model) }
        ToolbarItem(id: "series", placement: .primaryAction) { premium(loc("Series"), "square.stack") { SeriesButton(model: model, series: model.series) } }
        helpItems
    }

    /// What helps while shooting. Apart from the others, because a toolbar takes at most ten items at a time.
    @ToolbarContentBuilder private var helpItems: some CustomizableToolbarContent {
        ToolbarItem(id: "onSet", placement: .primaryAction) { premium(loc("On Set"), "binoculars") { OnSetButton(model: model, onSet: model.onSet, voice: model.voice) } }
        ToolbarItem(id: "controls", placement: .primaryAction) { ControlsButton(settings: settings) }.defaultCustomization(offersSimple ? .visible : .hidden)
    }

    /// What the camera is set to, and the line for everything else.
    @ToolbarContentBuilder private var middle: some CustomizableToolbarContent {
        ToolbarItem(id: "mode", placement: .principal) { ModePicker(model: model) }
        CommandBarItem(box: settings.box, place: isSimple ? .simple : .shooting, model: model)
    }

    @ToolbarContentBuilder private var placeItems: some CustomizableToolbarContent {
        MarkItem()
        ToolbarItem(id: "shoot", placement: .navigation) { premium(loc("Shoot and Sets"), "folder") { ShootButton(model: model) } }.customizationBehavior(.disabled)
        // At the same places in the library, so nothing can go before them.
        PlaceItem(library: model.library)
        ToolbarItem(id: "import", placement: .navigation) { premium(loc("Import Photos"), "square.and.arrow.down") { ImportButton(importer: model.importer) } }.customizationBehavior(.disabled)
        // Few need it, so it waits in View > Customize Toolbar.
        ToolbarItem(id: "night", placement: .primaryAction) { NightButton(night: settings.night) }.defaultCustomization(.hidden)
    }
}

// MARK: Buttons

private struct ShootButton: View {
    @ObservedObject var model: ShootingModel
    @ViewState private var hasPhoto = false
    @Environment(\.keys) private var keys

    var body: some View {
        // While a photo is large, the way back, where the library has it too.
        LeadingButton(hasPhoto ? loc("Back to Live View") : loc("Shoot and Sets"), systemImage: hasPhoto ? "chevron.left" : "folder") {
            if hasPhoto { model.closeReview() } else { model.isChoosingSet = true }
        }
            .help(hasPhoto ? loc("Back to the live view (\(keys.switchKey(isBack: true).map { "\($0.title) or " } ?? "")Esc)") : keys.tip(loc("Change the set or start a new shoot"), .changeSet))
            .onReceive(model.desk.$current.map { $0 != nil }.removeDuplicates()) { hasPhoto = $0 }
            .matchedPopover(isPresented: $model.isChoosingSet, arrowEdge: .bottom) {
                ShootMenu(model: model, shoots: model.shoots, lightroom: model.lightroom, codes: model.codes)
            }
    }
}

private struct ClientButton: View {
    let model: ShootingModel
    @ObservedObject var client: ClientReview

    var body: some View {
        Button("Client", systemImage: "person.2") { client.isOpen.toggle() }
            .help("Show photos on a second display, or on the client's phone or tablet")
            .matchedPopover(isPresented: $client.isOpen, arrowEdge: .bottom) { ClientPanel(model: model, client: client) }
    }
}

private struct CameraButton: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject private var shoots: ShootBook
    @ObservedObject private var lightroom: LightroomLink
    @ObservedObject private var copies: SecondCopies
    @ObservedObject private var space: DriveSpace
    let isShort: Bool
    @ViewState private var isOpen = false

    init(model: ShootingModel, isShort: Bool) {
        (self.model, self.isShort) = (model, isShort)
        (shoots, lightroom, copies, space) = (model.shoots, model.lightroom, model.copies, model.space)
    }

    var body: some View {
        Button { isOpen = true } label: {
            Label(title, systemImage: model.hasLowBattery ? "battery.25percent" : needsAttention ? "exclamationmark.triangle" : "camera")
                .labelStyle(CameraLabelStyle(isShort: isShort))
                .monospacedDigit()
        }
        .help(isShort ? loc("\(title). The camera, its connection and Lightroom Classic") : loc("The camera, its connection and Lightroom Classic"))
        .accessibilityValue(model.hasLowBattery ? loc("Battery low") : needsAttention ? loc("Needs attention") : "")
        .matchedPopover(isPresented: $isOpen, arrowEdge: .bottom) { CameraDetails(model: model, lightroom: lightroom, copies: copies, space: space, importer: model.importer, sends: sends) }
    }

    private var sends: Bool { shoots.current?.sendsToLightroom == true }

    /// What the photographer should know about, but not be interrupted for. A slower cable works, so it is only named in the
    /// details. Photos that wait for Lightroom to be opened are fine too.
    private var needsAttention: Bool {
        model.hasLowBattery || space.rooms.contains { $0.level > .plenty } || copies.isAway || copies.fault != nil || (sends && ![.ready, .closed, .starting].contains(lightroom.state) && lightroom.waiting > 0)
    }

    private var title: String {
        guard let name = model.cameraName else { return loc("No Camera") }
        let short = name.replacingOccurrences(of: "Canon ", with: "")
        return model.camera.photosLeft.map { loc("\(short), \($0) left") } ?? short
    }
}

private struct CameraSettingsButton: View {
    @ObservedObject var model: ShootingModel

    var body: some View {
        Button("Camera Settings", systemImage: "camera.aperture") { model.showsCameraSettings.toggle() }
            // This symbol is partly see-through on its own, and would look switched off beside the others.
            .symbolRenderingMode(.monochrome)
            .tip(loc("RAW and JPEG, color, drive, focus and all other camera settings"), .cameraSettings)
            .matchedPopover(isPresented: $model.showsCameraSettings, arrowEdge: .bottom) {
                CameraSettingsPanel(model: model, neutral: model.neutral) { model.showsCameraSettings = false }
            }
    }
}

private struct SeriesButton: View {
    let model: ShootingModel
    @ObservedObject var series: SeriesControl

    var body: some View {
        Button("Series", systemImage: "square.stack") { series.isOpen.toggle() }
            .tip(loc("Bracketing, focus stacking, interval, timer and Bulb"), .series)
            .matchedPopover(isPresented: $series.isOpen, arrowEdge: .bottom) { SeriesPanel(model: model, series: series) }
    }
}

/// Brings everything, and takes away what not every photo needs.
private struct ControlsButton: View {
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        let isAll = settings.choices.showsAllControls
        Button { settings.choices.showsAllControls.toggle() } label: {
            Text(isAll ? loc("Fewer Controls") : loc("All Controls")).toolbarWords()
        }
        .tip(isAll ? loc("Show only what every photo needs") : loc("Show every dial, button and tool"), .allControls)
    }
}

/// The panels whose buttons are not in the simple toolbar. Their keys and menu items work all the same.
private struct MissingPanels: View {
    let model: ShootingModel

    var body: some View {
        // One view for each, because a view shows only one popover reliably.
        ZStack {
            SeriesPlace(model: model, series: model.series)
            OnSetPlace(model: model, onSet: model.onSet)
            ClientPlace(model: model, client: model.client)
        }
        // Outside a button, the panels would take the toolbar's large size.
        .controlSize(.regular)
    }

    private struct SeriesPlace: View {
        let model: ShootingModel
        @ObservedObject var series: SeriesControl

        var body: some View {
            Color.clear.matchedPopover(isPresented: $series.isOpen, arrowEdge: .bottom) { SeriesPanel(model: model, series: series) }
        }
    }

    private struct OnSetPlace: View {
        let model: ShootingModel
        @ObservedObject var onSet: OnSet

        var body: some View {
            Color.clear.matchedPopover(isPresented: $onSet.isOpen, arrowEdge: .bottom) {
                OnSetPanel(model: model, onSet: onSet, voice: model.voice, marks: model.marks)
            }
        }
    }

    private struct ClientPlace: View {
        let model: ShootingModel
        @ObservedObject var client: ClientReview

        var body: some View {
            Color.clear.matchedPopover(isPresented: $client.isOpen, arrowEdge: .bottom) { ClientPanel(model: model, client: client) }
        }
    }
}

private struct NightButton: View {
    let night: NightMode
    @ViewState private var isOpen = false

    var body: some View {
        Button("Night Mode", systemImage: "moon") { isOpen.toggle() }
            .tip(loc("Darken and redden the display"), .nightMode)
            .matchedPopover(isPresented: $isOpen, arrowEdge: .bottom) { NightPanel(night: night) }
    }
}

/// The shooting modes the computer may choose. On a camera with a real mode dial
/// the dial decides, so the mode is only shown.
private struct ModePicker: View {
    @ObservedObject var model: ShootingModel
    @Environment(\.keys) private var keys

    /// "Shooting mode. Press 1 to 8."
    private var tip: String {
        let all = KeyCommand.modes.prefix(model.shootingModes.count).compactMap { keys.shortcut(for: $0)?.title }
        guard let first = all.first, let last = all.last else { return loc("Shooting mode") }
        return loc("Shooting mode. Press \(first) to \(last).")
    }

    var body: some View {
        let modes = model.shootingModes
        let current = model.value(of: .mode)
        if modes.isEmpty {
            if let current {
                Text(loc("Mode \(current.name)")).padding(.horizontal, 8)
                    .help("This camera changes its shooting mode only on the camera itself, by its dial or menu.")
            }
        } else {
            ModeSwitch(model: model, modes: modes, current: current, tip: tip).equatable()
        }
    }
}

/// Holds still while nothing changes but the rest of the camera, which would lay out the whole toolbar anew each time.
struct ModeSwitch: View, Equatable {
    let model: ShootingModel
    let modes: [SettingValue]
    let current: SettingValue?
    let tip: String

    /// Another camera can have other modes.
    @MainActor private static var kept: (names: [String], segments: Segments)?

    private static func segments(for names: [String]) -> Segments {
        if let kept, kept.names == names { return kept.segments }
        let segments = Segments(loc("Shooting Mode"), names.map { SettingValue($0).title }, room: 16)
        kept = (names, segments)
        return segments
    }

    /// The glass goes first, and the rest of the screen follows when it has arrived.
    static func slide(to mode: SettingValue, in model: ShootingModel) {
        guard let kept, kept.names == model.shootingModes.map(\.name), let index = model.shootingModes.firstIndex(of: mode) else { return }
        model.holdsNews = true
        kept.segments.select(index)
        kept.segments.afterSlide { model.holdsNews = false }
    }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.modes == b.modes && a.current == b.current && a.tip == b.tip }

    var body: some View {
        let chosen = Binding(get: { modes.firstIndex { $0 == model.value(of: .mode) } ?? -1 },
                             set: { if modes.indices.contains($0) { model.set(.mode, to: modes[$0]) } })
        KeptPicker(segments: Self.segments(for: modes.map(\.name)), chosen: chosen, tip: tip)
    }
}

/// Two styles cannot change places in one view, so this one draws both.
private struct CameraLabelStyle: LabelStyle {
    let isShort: Bool

    func makeBody(configuration: Configuration) -> some View {
        if isShort {
            configuration.icon
        } else {
            // Never squeezed: when the window grew again, the toolbar left room for the first letter only.
            HStack(spacing: 6) { configuration.icon; configuration.title }.fixedSize()
        }
    }
}

/// What the camera button in the toolbar opens.
struct CameraDetails: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var lightroom: LightroomLink
    @ObservedObject var copies: SecondCopies
    @ObservedObject var space: DriveSpace
    @ObservedObject var importer: ImportModel
    let sends: Bool

    var body: some View {
        Form {
            Section(model.cameraName ?? loc("No Camera")) {
                if model.isConnected {
                    if let level = model.camera.battery {
                        LabeledContent("Battery") {
                            Label(loc("About \(level)%"), systemImage: "battery.\([0, 25, 50, 75, 100].min { abs($0 - level) < abs($1 - level) } ?? 100)percent")
                                .foregroundStyle(model.hasLowBattery ? AnyShapeStyle(Theme.alert) : AnyShapeStyle(.secondary))
                        }
                    }
                    if let left = model.camera.photosLeft { LabeledContent("Photos left on the card", value: left.formatted()) }
                    if !model.camera.keepsPhotosOnCard {
                        Label(copies.isOn ? loc("Photos go to the Mac and the second drive. The camera keeps none on its card.")
                            : loc("Photos go only to the Mac. The camera keeps none on its card. Settings > Files can save each one to a second drive too."),
                              systemImage: "info.circle").foregroundStyle(Theme.soft)
                    }
                    if model.isWireless { LabeledContent("Connection", value: loc("Wi-Fi")) }
                    if model.isWireless, !model.purchases.isBasic {
                        if let speed = model.timings.summary(.downloadRate) {
                            LabeledContent("Copying speed", value: loc("About \(speed.median.formatted(.number.precision(.fractionLength(speed.median < 10 ? 1 : 0)))) MB/s"))
                        }
                        Label(model.copiesOnlyJPEG ? loc("RAW files stay on the card. Import brings them in later.")
                            : loc("RAW files take a while over Wi-Fi. Settings > Files can leave them on the card and copy only the JPEG."), systemImage: "info.circle")
                            .foregroundStyle(Theme.soft)
                    }
                    if let link = model.link {
                        LabeledContent("Cable", value: link.name)
                        if !link.isFast {
                            Label("A USB 3 cable and port copy photos faster.", systemImage: "info.circle").foregroundStyle(Theme.soft)
                        }
                    }
                    if model.link?.isBehindHub == true {
                        Label("Connected through a hub. Plug it into the Mac itself if the connection drops.", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    }
                    if model.isUntried { Label("This model has not been tried with Clickstop.", systemImage: "questionmark.circle").foregroundStyle(.secondary) }
                } else {
                    Text(model.status).foregroundStyle(.secondary)
                }
            }
            CameraList(model: model)
            if model.purchases.isBasic {
                Section { PremiumNote(purchases: model.purchases, text: loc("Photos stay on the camera\u{2019}s card. Premium saves each one on this Mac."), isTall: true).frame(maxWidth: .infinity) }
            } else {
                Section("Copies") {
                    ForEach(space.rooms, id: \.name) { room in
                        LabeledContent(loc("Room on \(room.name)")) {
                            Text(loc("About \(room.photos.formatted()) photos"))
                                .foregroundStyle(room.level > .plenty ? AnyShapeStyle(Theme.alert) : AnyShapeStyle(Theme.soft))
                        }
                    }
                    if !importer.leftOnCard.isEmpty { LabeledContent("RAW files only on the card", value: importer.leftOnCard.count.formatted()) }
                    SecondCopyStatus(copies: copies, importer: importer)
                }
            }
            if sends { Section("Lightroom Classic") { LightroomStatus(lightroom: lightroom) } }
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}
