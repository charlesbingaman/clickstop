import AppKit
import Cameras
import CameraSimulator
import CommandBox
import LiveTools
import Shortcuts
import SwiftUI
import Testing
@testable import Clickstop

/// From what is typed to the simulated camera.
@MainActor
@Suite(.serialized) struct CommandBoxAppTests {
    @MainActor private struct Desk {
        let model = ShootingModel(), settings = ScreenSettings(), input = InputMonitor()
        var box: BoxModel { settings.box }
    }

    private func until(_ isDone: () -> Bool, place: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone(), sourceLocation: place)
    }

    private func desk(hasCamera: Bool = true) async throws -> Desk {
        let desk = Desk(), model = desk.model
        model.voice.model = model
        desk.box.begin(AppActions(model: model, settings: desk.settings, openWindow: EnvironmentValues().openWindow), desk.input) {}
        guard hasCamera else { return desk }
        model.startDemo(with: SimulatedCamera(photo: DemoPicture.jpeg(width: 480, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        try await until { model.hasFrame && !model.camera.choices.isEmpty }
        return desk
    }

    private func type(_ text: String, in desk: Desk) {
        desk.box.open()
        desk.box.text = text
        desk.box.run()
    }

    @Test func everySymbolExists() {
        let symbols = Set(KeyCommand.allCases.compactMap { CommandName.of($0)?.symbol } + BoxCatalog.all.map(\.symbol) + BoxCatalog.panes.map(\.entry.symbol))
        let missing = symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        #expect(missing.isEmpty, "\(missing.sorted())")
    }

    @Test func turnsWhatWasTyped() async throws {
        let desk = try await desk(), camera = desk.model
        type("manual mode, f8, ISO 200", in: desk)
        #expect(!desk.box.isOpen)
        try await until { camera.camera.values[.aperture]?.name == "f/8" && camera.camera.values[.iso]?.amount == 200 }
        try await until { desk.box.notice != nil }
        #expect(desk.box.notice?.isProblem == false)
        // What was done is offered again, and said to be so already.
        desk.box.open()
        #expect(desk.box.rows.first?.group == .recent)
        desk.box.text = "f22"
        #expect(desk.box.rows.first?.isPossible == false, "\(desk.box.rows.prefix(2))")
        // Return on a dim line does nothing, and the box stays.
        desk.box.run()
        #expect(desk.box.isOpen)
    }

    /// One stack, and then the shutter does what it did before.
    @Test func startsOneSeriesAndNoOther() async throws {
        let desk = try await desk(), model = desk.model, before = model.series.plan
        #expect(before.isJustOnePhoto)
        type("focus stack, front to back, 3 photos", in: desk)
        try await until { model.series.isRunning }
        #expect(model.series.plan.stackCount == 3 && model.series.plan.stackDirection == .far)
        try await until { !model.series.isRunning }
        #expect(model.series.plan == before)
        try await until { model.desk.items.count == 3 }
    }

    /// Closed without a start, the shutter does what it did before, now and after the next launch.
    @Test func opensThePanelFilledIn() async throws {
        let desk = try await desk(), series = desk.model.series, before = series.plan
        type("timelapse", in: desk)
        try await until { series.isOpen && series.plan.rounds == 0 }
        #expect(!series.isRunning && SeriesControl().plan == before)
        series.isOpen = false
        try await until { series.plan == before }
        #expect(!series.isRunning && SeriesControl().plan == before)
        // What was changed by hand in the panel stays.
        type("timelapse", in: desk)
        try await until { series.isOpen && series.plan.rounds == 0 }
        // Still one photo at a time, because the tests share what is saved.
        var byHand = before
        byHand.stackCount += 1
        series.plan = byHand
        series.isOpen = false
        try await until { SeriesControl().plan == byHand }
        #expect(series.plan == byHand)
        series.plan = before
    }

    /// With few controls on screen a panel opens all the same, and the screen stays simple.
    @Test func opensAPanelOnTheSimpleScreen() async throws {
        let desk = try await desk()
        desk.settings.choices.showsAllControls = false
        type("timelapse", in: desk)
        try await until { desk.model.series.isOpen }
        #expect(!desk.settings.choices.showsAllControls && desk.model.series.plan.rounds == 0)
        desk.model.series.isOpen = false
        try await until { desk.model.series.plan.isJustOnePhoto }
    }

    /// "Hide" hides, however often it is said.
    @Test func neverTurnsTheWrongWay() async throws {
        let desk = try await desk()
        for _ in 0..<2 {
            type("hide the grid", in: desk)
            try await until { !desk.settings.choices.showsGuides }
            try await Task.sleep(for: .milliseconds(60))
            #expect(!desk.settings.choices.showsGuides)
        }
        type("show the grid", in: desk)
        try await until { desk.settings.choices.showsGuides }
    }

    @Test func goesOnWithTheValuesOfASetting() async throws {
        let desk = try await desk(), box = desk.box
        box.open()
        box.text = "aperture"
        box.run()
        #expect(box.isOpen && box.scope == .aperture && box.text.isEmpty)
        #expect(box.rows.indices.contains(box.selected) && box.rows[box.selected].isNow)
        box.stepBack()
        #expect(box.isOpen && box.scope == nil)
        box.stepBack()
        #expect(!box.isOpen)
    }

    @Test func findsPhotosAndStartsShoots() async throws {
        let desk = try await desk(hasCamera: false)
        type("show my picks", in: desk)
        try await until { desk.model.library.isOpen && desk.model.library.filter.text == "is:pick" }
        type("new shoot called Autumn menu", in: desk)
        try await until { desk.model.shoots.current?.name == "Autumn menu" }
        // Nothing is dim without a reason.
        desk.box.open()
        for command in KeyCommand.allCases {
            guard let title = CommandName.of(command)?.title else { continue }
            desk.box.text = title
            for row in desk.box.rows where !row.isPossible { #expect(row.note?.isEmpty == false, "\(row)") }
        }
    }

    /// Keys and scrolling belong to the box while it is open.
    @Test func keepsTheKeysOfTheScreenOut() async throws {
        let desk = try await desk(hasCamera: false)
        #expect(!desk.input.isCovered())
        desk.box.toggle()
        #expect(desk.input.isCovered())
        desk.box.toggle()
        #expect(!desk.input.isCovered())
    }

    /// What is typed before the box is drawn is in it, and nothing on the screen below hears it.
    @Test func losesNoEarlyLetter() async throws {
        let desk = try await desk()
        func press(_ letter: String, _ code: UInt16) throws -> Bool {
            desk.input.onEarlyKey(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code)))
        }
        desk.box.open()
        for (letter, code) in [("f", 3), ("8", 28), ("x", 7)] as [(String, UInt16)] { #expect(try press(letter, code)) }
        #expect(try press("\u{7f}", 51) && desk.box.text == "f8")
        #expect(try press("\r", 36) && !desk.box.isOpen)
        try await until { desk.model.camera.values[.aperture]?.name == "f/8" }
    }

    /// Fast enough to be drawn between two letters.
    @Test func isQuick() async throws {
        let desk = try await desk(), clock = ContinuousClock()
        desk.box.open()
        // The manual is prepared once, when the app starts.
        desk.box.text = "how do I start"
        var slowest = Duration.zero
        for text in ["f", "focus", "focus stack, front to back, 20 photos", "how do i connect over wifi", "f8, ISO 100, hide the grid and stack 20 photos"] { slowest = max(slowest, clock.measure { desk.box.text = text }) }
        print("Slowest list: \(slowest)")
        #expect(slowest < .milliseconds(400))
    }

    /// Every switch of the box has a state, or it could turn the wrong way.
    @Test func knowsEachSwitch() async throws {
        let desk = try await desk(hasCamera: false)
        let actions = AppActions(model: desk.model, settings: desk.settings, openWindow: EnvironmentValues().openWindow)
        for command in KeyCommand.allCases where CommandName.of(command)?.isSwitch == true && command != .sidebar { #expect(actions.isOn(command) != nil, "\(command)") }
    }

    /// What the catalog promises is there, and says why if it cannot be done.
    @Test func doesEverythingInTheCatalog() async throws {
        for hasCamera in [false, true] {
            let desk = try await desk(hasCamera: hasCamera)
            let entries = BoxEntries.collect(AppActions(model: desk.model, settings: desk.settings, openWindow: EnvironmentValues().openWindow)) {}
            let ids = entries.map(\.entry.id)
            #expect(Set(ids).count == ids.count)
            #expect(Set(BoxCatalog.all.map(\.id)).subtracting(ids).isEmpty, "\(Set(BoxCatalog.all.map(\.id)).subtracting(ids))")
            for entry in entries {
                let isSwitch = if case .turn = entry.deed { true } else { false }
                #expect((entry.entry.isOn != nil) == isSwitch, "\(entry.entry.id)")
            }
        }
    }

    /// Several of them in one sentence, each with its state.
    @Test func turnsTheScreenAsTyped() async throws {
        let desk = try await desk(), settings = desk.settings
        type("red peaking, square crop, overlay opacity 30%, zebra 90% and histogram at the bottom right", in: desk)
        try await until { settings.choices.histogramCorner == .bottomRight }
        #expect(settings.choices.tools.peaking && settings.choices.tools.peakingColor == .red && settings.choices.overlaySet.crop.ratio == FrameRatio(1, 1))
        #expect(abs(settings.choices.picture.opacity - 0.3) < 0.001 && settings.choices.tools.highlights && settings.choices.tools.highlightLimit == 90)
        for _ in 0..<2 {
            type("don\u{2019}t show new photos large", in: desk)
            try await until { !settings.choices.showsNewPhotos }
            try await Task.sleep(for: .milliseconds(60))
            #expect(!settings.choices.showsNewPhotos)
        }
        type("clean view", in: desk)
        try await until { !settings.choices.tools.peaking && !settings.choices.showsHistogram && !settings.choices.showsLastPhoto }
        let count = settings.setups.count
        type("save setup as Bench test", in: desk)
        try await until { settings.setups.count == count + 1 }
        #expect(settings.setups.last?.name == "Bench test")
        settings.setups.removeLast()
        type("raw plus jpeg and burst mode", in: desk)
        try await until { desk.model.camera.values[.quality]?.name.contains("+") == true && desk.model.camera.isContinuous }
    }

    /// Return does nothing on a guess, and an answer is told.
    @Test func guessesNothingAndAnswers() async throws {
        let desk = try await desk(), box = desk.box
        box.open()
        box.text = "lock the focus"
        #expect(box.rows.first?.group == .guesses && box.selected == -1)
        box.run()
        #expect(box.isOpen)
        box.move(1)
        #expect(box.selected == 0)
        box.text = "how much battery is left"
        #expect(box.rows.first?.title.hasPrefix("Battery: ") == true, "\(box.rows.prefix(2))")
        box.run()
        try await until { box.notice?.words.hasPrefix("Battery: ") == true }
        box.open()
        box.text = "?"
        #expect(box.rows.count > 200)
        box.close()
    }

    /// On a photo that is open, light and crop are that photo's, and the camera stays as it is.
    @Test func adjustsThePhotoOnScreen() async throws {
        let desk = try await desk(), model = desk.model, settings = desk.settings
        type("make the photo a stop brighter", in: desk)
        #expect(desk.box.isOpen && desk.box.rows.first?.note == "Open a photo first")
        desk.box.close()
        model.takePhoto(autofocus: false)
        try await until { !model.desk.items.isEmpty }
        model.desk.show(at: 0)
        let aperture = model.camera.values[.aperture]
        type("1 1/3 stops brighter, tint +10 and crop to 1:1", in: desk)
        try await until { model.desk.cropping != nil }
        model.desk.finishCrop()
        let look = model.desk.adjustment
        #expect(abs(look.exposure - 1.33) < 0.01 && (look.tint == 10 || look.balance != nil) && look.crop != nil, "\(look)")
        #expect(settings.choices.cull.showsAdjusting && model.camera.values[.aperture] == aperture)
        // Exported while the crop is still drawn, it goes along.
        model.desk.toggleCropping()
        model.desk.chooseCropRatio(FrameRatio(4, 5))
        model.desk.export(model.desk.items)
        let crop = try #require(model.desk.current.flatMap { model.desk.marks.adjustment(of: $0.id).crop })
        #expect(model.desk.cropping == nil && model.exported != nil && crop != look.crop)
        model.exported = nil
        type("a stop darker", in: desk)
        try await until { abs(model.desk.adjustment.exposure - 0.33) < 0.01 }
        type("remove the crop", in: desk)
        try await until { model.desk.adjustment.crop == nil }
        #expect(abs(model.desk.adjustment.exposure - 0.33) < 0.01)
        if model.desk.current?.rawFile == nil {
            desk.box.open()
            desk.box.text = "5600 kelvin"
            #expect(desk.box.rows.first?.isPossible == false)
            desk.box.close()
        }
        type("remove all adjustments", in: desk)
        try await until { model.desk.adjustment.isEmpty }
    }

    /// It never takes the room of a button or of the title, and wherever it is narrow there is still something to click.
    @Test func theBarFitsBesideTheRest() {
        for window in stride(from: CGFloat(1100), through: 2600, by: 20) {
            for modes in 0...8 {
                guard let width = BarPlace.shooting.width(in: window, modes: modes) else {
                    #expect(window < 1140 && modes > 0)
                    continue
                }
                #expect(width <= 420 && (width == 84 || width >= BarPlace.least))
                if width > 84 { #expect(width + 860 <= window) }
            }
            for place in [BarPlace.simple, .culling] { #expect((place.width(in: window) ?? 0) >= 84) }
            // While someone searches the library, its buttons keep their places.
            if let width = BarPlace.library.width(in: window) { #expect(window >= 1240 && (width == 84 || width + 1130 <= window)) } else { #expect(window < 1240) }
        }
        #expect(BarPlace.shooting.width(in: 1512) == 420 && (BarPlace.shooting.width(in: 1512, modes: 5) ?? 0) >= 280)
    }
}
