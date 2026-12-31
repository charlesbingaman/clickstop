import AppKit
import Cameras
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// Does what a command says, for the menu bar and for keys. A screen does by itself what only it can, and leaves the rest to this.
@MainActor
struct AppActions {
    let model: ShootingModel
    let settings: ScreenSettings
    let openWindow: OpenWindowAction

    var library: LibraryModel { model.library }
    private var importer: ImportModel { model.importer }
    private var shoots: ShootBook { model.shoots }

    /// The screen must not change behind what is being filled in.
    var hasSheet: Bool { importer.isOpen || shoots.isChoosing || model.isChoosingSet }
    /// The photos on screen, in the library or beside the live view.
    var shown: PhotoDesk { library.isOpen ? library.desk : model.desk }
    var isLarge: Bool { shown.current != nil }
    var isGrid: Bool { library.isOpen && !library.isCulling }
    /// Whether there is a photo that a command is for.
    var hasPhoto: Bool { isLarge || (isGrid && !library.selection.isEmpty) }

    /// The sidebar on screen. The main window shows the first of these that is open: the import, the marking editor or the library.
    var sidebar: SidebarPlace? {
        if importer.isOpen { return nil }
        return settings.editedMarkSet != nil ? .marks : isGrid ? .library : nil
    }

    /// False if it cannot be done now.
    @discardableResult
    func run(_ command: KeyCommand) -> Bool {
        guard let action = action(for: command) else { return false }
        action()
        return true
    }

    /// Whether the free version leaves it out. It then opens the window that sells Premium.
    func isLocked(_ command: KeyCommand) -> Bool {
        model.purchases.isBasic && command.needsPremium(isPhoto: isLarge || (command == .inspector && library.isOpen))
    }

    /// Nil if it cannot be done now, or only by the screen that is on.
    func action(for command: KeyCommand) -> (() -> Void)? {
        if isLocked(command) { return model.purchases.offer }
        func when(_ isPossible: Bool, _ action: @escaping () -> Void) -> (() -> Void)? { isPossible ? action : nil }
        func flip(_ path: WritableKeyPath<ScreenChoices, Bool>) -> () -> Void { { settings.choices[keyPath: path].toggle() } }
        /// For the photo that is large, or else for the live view.
        func assist(_ path: WritableKeyPath<ScreenChoices, Bool>) -> () -> Void { isLarge ? { shown.perform(command, settings) } : flip(path) }

        if let mark = command.mark { return when(hasPhoto) { isGrid ? library.run(mark) : shown.run(mark) } }
        if let index = KeyCommand.setups.firstIndex(of: command) {
            return when(settings.setups.indices.contains(index)) { settings.use(settings.setups[index], on: model) }
        }
        switch command {
        // Taking photos
        case .takePhoto: return when(model.isConnected) { model.pressShutter() }
        case .takeWithoutFocus: return when(model.isConnected) { model.takePhoto(autofocus: false) }
        case .series: return when(model.isConnected) { model.series.isOpen = true }
        case .focusBeforeShot: return flip(\.usesAutofocus)
        case .recordMovie: return when(model.canRecord, model.toggleMovie)
        case .recordLiveView: return when(model.recorder.since != nil || model.hasFrame, model.toggleLiveRecording)
        case .nextCamera: return when(model.canSwitchCamera && !model.others.isEmpty, model.showNextCamera)
        case .allCameras: return when(!model.others.isEmpty) { model.firesAll.toggle() }

        // Live view
        case .switchView: return action(for: model.desk.current == nil ? .newestPhoto : .liveView)
        case .newestPhoto: return when(!library.isOpen && !hasSheet && !model.desk.items.isEmpty) { model.desk.show(at: 0) }
        case .liveView: return when(!library.isOpen && !hasSheet && model.desk.current != nil, model.closeReview)
        case .zoom: return isLarge ? { shown.toggleZoom() } : when(model.isConnected && !library.isOpen, model.toggleZoom)
        case .rotateLeft, .rotateRight:
            let degrees = command == .rotateLeft ? -90 : 90
            if isGrid { return when(!importer.isOpen && !library.selection.isEmpty) { library.turn(by: degrees) } }
            return when(!importer.isOpen) { isLarge ? shown.turn(by: degrees) : settings.turnLiveView(by: degrees, on: model) }
        case .autoRotate: return { settings.toggleAutoRotation(of: model) }
        // Where the bar beside the picture is, which it opens from.
        case .assistants:
            let isLive = model.isConnected && !library.isOpen && !settings.isEditingLines
            return when(importer.isOpen ? importer.cull.isOpen : isLarge || isLive) { settings.showsAssistants.toggle() }
        case .histogram: return assist(\.showsHistogram)
        case .nextScope: return when(!isGrid) { settings.nextScope(isPhoto: isLarge) }
        case .highlights: return assist(\.tools.highlights)
        case .shadows: return assist(\.tools.shadows)
        case .focusAreas: return assist(\.showsFocus)
        case .overlays: return assist(\.showsGuides)
        case .nextGrid: return when(!isGrid) { settings.showNextGrid(isPhoto: isLarge) }
        case .falseColor: return flip(\.tools.falseColor)
        case .mono: return flip(\.tools.mono)
        case .peaking: return flip(\.tools.peaking)
        case .pictureOverlay: return flip(\.showsLastPhoto)
        case .mirror: return flip(\.isMirrored)
        case .focusControls: return when(model.focus.canMove) { model.focus.isOpen.toggle() }
        case .focusNearer: return when(model.focus.canMove) { model.focus.move(-1) }
        case .focusFarther: return when(model.focus.canMove) { model.focus.move(1) }
        case .focusMuchNearer: return when(model.focus.canMove) { model.focus.move(-1, .large) }
        case .focusMuchFarther: return when(model.focus.canMove) { model.focus.move(1, .large) }
        case .ownLines: return when(model.hasFrame) { settings.isEditingLines ? settings.stopEditingLines() : settings.editLines() }
        case .depth: return when(model.depthTool != nil, model.toggleDepth)

        // Camera settings
        case .cameraSettings: return when(model.isConnected) { model.showsCameraSettings = true }
        case .customizeControls: return when(!hasSheet && !library.isOpen && settings.editedMarkSet == nil && model.desk.current == nil) { settings.isChoosingControls.toggle() }
        case .allControls: return when(!library.isOpen) { settings.choices.showsAllControls.toggle() }
        case .resetExposure: return when(CameraStatus.exposure.contains(where: model.camera.canBeAuto), model.resetExposure)
        case .neutral: return when(model.hasFrame, model.neutral.begin)

        // Looking at photos
        case .nextPhoto, .previousPhoto, .nextGroup, .previousGroup, .firstPhoto, .lastPhoto, .nextUnrated, .compare, .keepOnly, .draw:
            return when(isLarge) { shown.perform(command, settings) }
        case .adjust, .crop, .showOriginal, .darker, .brighter, .cooler, .warmer: return when(isLarge && !shown.isOnCard) { shown.perform(command, settings) }
        case .combine:
            if isGrid { return when(library.selection.count > 1, library.combine) }
            return when(isLarge && !shown.isOnCard, shown.toggleCombined)
        case .openLarge: return when(isGrid && library.count > 0) { library.cull() }
        case .backToLibrary: return when(library.isOpen && !isGrid, library.stopCulling)
        case .closeUps: return when(isLarge || importer.cull.isOpen) { settings.choices.cull.showsCloseUps.toggle() }
        case .photoInfo: return isGrid ? { Self.flipDefault("showsPhotoInfo", usual: false) } : assist(\.showsExposure)
        case .showDrawings: return { Pen.toggleShown(shown) }
        case .layOver: return when(!library.isOpen && isLarge, layOver)
        case .sendToLightroom: return when(hasPhoto) { isGrid ? library.run(.lightroom) : shown.run(.lightroom) }
        case .sendDescription: return when(hasPhoto, sendDescription)
        case .clientPreview:
            return when(!hasSheet && !shown.isOnCard && (isLarge || (isGrid && library.activeItem != nil))) { model.previewed = shown.current ?? library.activeItem }
        case .editMarkingButtons: return when(settings.editedMarkSet == nil && !importer.isOpen) { settings.editedMarkSet = shown.markSet ?? 0 }

        // Shoots and library
        case .newShoot: return { shoots.isChoosing = true }
        case .newSet, .changeSet: return when(shoots.current != nil) { model.isChoosingSet = true }
        case .barcodes: return when(shoots.current != nil) { model.codes.isOn.toggle() }
        case .shoot: return when(!hasSheet) { library.isOpen = false }
        case .library: return when(!hasSheet) { library.isOpen = true }
        case .findPhotos: return when(!hasSheet && !(library.isOpen && library.isCulling)) { (library.isOpen, library.isSearching) = (true, true) }
        case .saveSearch: return when(isGrid && library.isFiltered) { library.isNamingSearch = true }
        case .largerPhotos: return when(isGrid) { Self.changeGrid(by: 40) }
        case .smallerPhotos: return when(isGrid) { Self.changeGrid(by: -40) }
        case .export: return when(!hasSheet && !shown.isOnCard && (isLarge || (isGrid && !library.selection.isEmpty)), export)
        case .copyToFolder: return when(library.isOpen && (library.isCulling || !library.choice.photos.isEmpty), library.copyPhotos)
        case .showInFinder: return model.showFolder
        case .addFolder: return when(!importer.isOpen && !shoots.isChoosing, library.addFolder)

        // Importing
        case .importPhotos: return when(!importer.isOpen && !shoots.isChoosing) { importer.isOpen = true }
        case .importFolder: return when(importer.phase != .copying && !shoots.isChoosing, importer.chooseFolder)
        case .startImport: return when(importer.isOpen && importer.canStart, importer.startOrAsk)
        case .stopImport: return when(importer.phase == .copying, importer.stop)
        case .cullImported: return when(importer.canCull, importer.cullImported)

        // On set
        case .onSet: return { (library.isOpen, model.onSet.isOpen) = (false, true) }
        case .watchSet: return { model.onSet.choices.watchesSet.toggle() }
        case .useReference: return when(!library.isOpen) { _ = model.onSet.useShown() }
        case .flipReference: return when(!library.isOpen && model.onSet.canFlip, model.onSet.flip)
        case .findFlaws: return when(!library.isOpen, model.onSet.findFlaws)
        case .voice: return when(VoiceControl.isAvailable) { model.voice.isOn ? model.voice.stop() : model.voice.start() }

        // Windows and display
        case .saveSetup: return { settings.isNamingSetup = true }
        case .inspector:
            if importer.isOpen { return { importer.showsInspector.toggle() } }
            return library.isOpen ? when(isGrid) { Self.flipDefault("showsPhotoInfo", usual: false) } : { settings.showsInspector.toggle() }
        case .sidebar: return sidebar.map { place in { Self.flipDefault(place.shows, usual: true) } }
        case .clientDisplay: return { model.client.display(!model.client.isDisplaying, open: openWindow) }
        case .shareWithClient: return { model.client.isOpen = true }
        case .commandBox: return when(!shoots.isChoosing && model.previewed == nil && model.exported == nil) { settings.box.toggle() }
        case .phoneRemote: return { openWindow(id: PhoneRemote.window) }
        case .wireless: return { openWindow(id: WirelessCameras.window) }
        case .nightMode: return { settings.night.isOn.toggle() }
        case .help: return { openWindow(id: "shortcuts") }
        case .activityLog: return { openWindow(id: "activity") }
        case .manual: return { settings.help.show(settings.help.page) }
        case .tour: return { settings.help.show(.start) }
        case .practiceKeys: return { settings.help.show(.practice) }

        default: return nil
        }
    }

    /// Whether something that is switched on and off is on now, where the command would work. Nil if it has no such state.
    func isOn(_ command: KeyCommand) -> Bool? {
        func kept(_ key: String, usual: Bool) -> Bool { Storage.defaults.object(forKey: key) as? Bool ?? usual }
        let live = settings.choices, photo = settings.choices.cull
        switch command {
        case .focusBeforeShot: return live.usesAutofocus
        case .allCameras: return model.firesAll
        case .autoRotate: return model.followsCamera
        case .histogram: return isLarge ? photo.showsTones : live.showsHistogram
        case .highlights: return isLarge ? photo.showsHighlights : live.tools.highlights
        case .shadows: return isLarge ? photo.showsShadows : live.tools.shadows
        case .focusAreas: return isLarge ? photo.showsFocusPoints : live.showsFocus
        case .overlays: return isLarge ? photo.showsGuides : live.showsGuides
        case .photoInfo: return isGrid ? kept("showsPhotoInfo", usual: false) : isLarge ? photo.showsDetails : live.showsExposure
        case .falseColor: return live.tools.falseColor
        case .mono: return live.tools.mono
        case .peaking: return live.tools.peaking
        case .pictureOverlay: return live.showsLastPhoto
        case .mirror: return live.isMirrored
        case .focusControls: return model.focus.isOpen
        case .depth: return model.showsDepth
        case .showDrawings: return kept(Pen.shows, usual: true)
        case .closeUps: return photo.showsCloseUps
        case .adjust: return photo.showsAdjusting
        case .barcodes: return model.codes.isOn
        case .watchSet: return model.onSet.choices.watchesSet
        case .voice: return model.voice.isOn
        case .inspector: return importer.isOpen ? importer.showsInspector : library.isOpen ? kept("showsPhotoInfo", usual: false) : settings.showsInspector
        case .sidebar: return sidebar.map { kept($0.shows, usual: true) }
        case .clientDisplay: return model.client.isDisplaying
        case .nightMode: return settings.night.isOn
        case .allControls: return live.showsAllControls
        default: return nil
        }
    }

    // MARK: What takes more than a line

    private static func flipDefault(_ key: String, usual: Bool) {
        Storage.defaults.set(!(Storage.defaults.object(forKey: key) as? Bool ?? usual), forKey: key)
    }

    private static func changeGrid(by change: Double) {
        let size = (Storage.defaults.object(forKey: "gridSize") as? Double ?? LibraryView.usualSize) + change
        Storage.defaults.set(min(max(size, LibraryView.sizes.lowerBound), LibraryView.sizes.upperBound), forKey: "gridSize")
    }

    /// While culling, the picks are what is wanted. Otherwise it is the photo or photos on show.
    private func export() {
        let picks = library.isOpen && library.isCulling ? library.picks : []
        let items = shown.combined?.items ?? (!picks.isEmpty ? picks : isGrid ? library.selectedItems : shown.isComparing ? shown.compared : [shown.current].compactMap { $0 })
        model.export(items)
    }

    /// The caption and keywords that the Mac wrote or someone corrected.
    private func sendDescription() {
        let items = isGrid ? library.selectedItems : [shown.current].compactMap { $0 }
        if model.describe(items.map(\.record)) == 0 {
            model.report(loc("These photos are not described yet. The Mac does that in the library when nothing else is going on."))
        } else if isLarge {
            shown.say(loc("Description sent to Lightroom"), canUndo: false)
        }
    }

    /// Compares the next shot with the photo on screen.
    private func layOver() {
        let desk = model.desk
        guard let item = desk.current else { return }
        Task {
            do {
                guard let image = await item.image(maxPixels: 2400) else { throw CocoaError(.fileReadCorruptFile) }
                try settings.overlay(image, title: item.name)
                desk.close()
            } catch {
                model.report(loc("The photo could not be used. \(error.localizedDescription)"))
            }
        }
    }
}

extension ScreenSettings {
    func turnLiveView(by degrees: Int, on model: ShootingModel) {
        if let new = model.turnLiveView(by: degrees) { choices.turn = new }
    }

    /// Off, the live view stays as it is now. If it was only turned by hand against the camera, it goes back to the camera.
    func toggleAutoRotation(of model: ShootingModel) { rotate(model, to: model.followsCamera ? model.turn : nil) }

    /// - Parameter turn: how the live view stays from now on. Nil if it is to turn with the camera.
    func rotate(_ model: ShootingModel, to turn: LiveTurn?) {
        if let turn { choices.turn = turn }
        choices.rotatesWithCamera = turn == nil
        model.rotate(by: choices)
        if turn == nil { model.followCamera() }
    }
}

// MARK: Commands and what they stand for

extension KeyCommand {
    /// The mark that it gives.
    var mark: MarkAction? {
        switch self {
        case .pick: .flag(.pick)
        case .reject: .flag(.reject)
        case .clearMarks: .clear
        case .red: .color(.red)
        case .yellow: .color(.yellow)
        case .green: .color(.green)
        case .blue: .color(.blue)
        case .purple: .color(.purple)
        default: Self.stars.firstIndex(of: self).map(MarkAction.stars)
        }
    }

    private static let settings: [KeyCommand: CameraSetting] = [
        .shutterSpeed: .shutterSpeed, .aperture: .aperture, .iso: .iso, .compensation: .exposureCompensation, .kelvin: .kelvin, .quality: .quality,
        .whiteBalance: .whiteBalance, .drive: .drive, .metering: .metering, .focusMode: .focusMode, .focusArea: .focusArea, .pictureStyle: .pictureStyle,
        .aspectRatio: .aspectRatio, .shutterType: .shutterType,
    ]

    /// The camera setting that it chooses or opens.
    var setting: CameraSetting? { Self.settings[self] }

    init?(_ setting: CameraSetting) {
        guard let command = Self.settings.first(where: { $0.value == setting })?.key else { return nil }
        self = command
    }

    init?(_ mark: MarkAction) {
        guard let command = Self.allCases.first(where: { $0.mark == mark }) else { return nil }
        self = command
    }
}

extension PhotoDesk {
    /// Does what a command says to the photo on show. False if the command is about something else.
    @discardableResult
    func perform(_ command: KeyCommand, _ settings: ScreenSettings) -> Bool {
        // Keys come here straight from the photo page.
        if settings.isLocked(command, in: .photo) {
            settings.offer()
            return true
        }
        if let mark = command.mark {
            run(mark)
            return true
        }
        /// They stay on from photo to photo.
        func toggle(_ choice: WritableKeyPath<CullChoices, Bool>, _ words: String? = nil) {
            settings.choices.cull[keyPath: choice].toggle()
            // On a photo without any there would be nothing to see.
            if let words, settings.choices.cull[keyPath: choice] { say(words, canUndo: false) }
        }
        let limits = settings.choices.cull.limits
        switch command {
        case .nextPhoto: next(1)
        case .previousPhoto: next(-1)
        case .nextGroup: nextGroup(1)
        case .previousGroup: nextGroup(-1)
        case .firstPhoto: showEnd(isLast: false)
        case .lastPhoto: showEnd(isLast: true)
        case .nextUnrated: nextUnrated()
        case .zoom: toggleZoom()
        case .compare: toggleCompare()
        case .keepOnly: keepOnly()
        case .combine: toggleCombined()
        case .draw: toggleDrawing()
        case .showDrawings: Pen.toggleShown(self)
        case .adjust: toggle(\.showsAdjusting)
        case .crop: toggleCropping()
        case .showOriginal: toggleOriginal()
        case .darker: step(.exposure, by: -1)
        case .brighter: step(.exposure, by: 1)
        case .cooler: step(.temperature, by: -1)
        case .warmer: step(.temperature, by: 1)
        case .rotateLeft: turn(by: -90)
        case .rotateRight: turn(by: 90)
        case .histogram: toggle(\.showsTones)
        case .nextScope: settings.nextScope(isPhoto: true)
        case .highlights: toggle(\.showsHighlights, loc("Highlights from \(Int(limits.highlights))% are red"))
        case .shadows: toggle(\.showsShadows, loc("Shadows up to \(Int(limits.shadows))% are blue"))
        case .photoInfo: toggle(\.showsDetails)
        case .focusAreas: toggle(\.showsFocusPoints)
        case .overlays: toggle(\.showsGuides)
        case .nextGrid: settings.showNextGrid(isPhoto: true)
        default: return false
        }
        return true
    }
}
