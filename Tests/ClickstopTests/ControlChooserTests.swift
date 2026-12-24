import Cameras
import Foundation
import Testing
@testable import Clickstop

/// Which dials and buttons are beside the live view.
@Suite struct ControlChooserTests {
    private let trio: [CameraSetting] = [.shutterSpeed, .aperture, .iso]

    private func camera(_ mode: String, whiteBalance: String = "Daylight") -> CameraStatus {
        var camera = CameraStatus()
        camera.values = [.mode: SettingValue(mode), .iso: SettingValue("100", amount: 100), .whiteBalance: SettingValue(whiteBalance)]
        camera.choices[.iso] = [SettingValue("100", amount: 100)]
        return camera
    }

    @Test func startsWithTheMainThreeAndCompensation() {
        #expect(ScreenChoices().dials == trio + [.exposureCompensation])
        // Also in M, so that no dial moves when the mode changes.
        #expect(CameraSetting.dials(ScreenChoices().dials, for: camera("M")) == trio + [.exposureCompensation])
    }

    @Test(arguments: ["P", "Tv", "Av", "Fv"]) func automaticModesBringCompensation(mode: String) {
        #expect(CameraSetting.dials(trio, for: camera(mode)) == trio + [.exposureCompensation])
        #expect(CameraSetting.dials([.iso, .kelvin], for: camera(mode)) == [.iso, .exposureCompensation, .kelvin])
        #expect(CameraSetting.dials([.exposureCompensation, .iso], for: camera(mode)) == [.exposureCompensation, .iso], "The chosen order stays")
    }

    @Test func manualLeavesOutWhatIsSwitchedOff() {
        #expect(CameraSetting.dials(trio, for: camera("M")) == trio)
        #expect(CameraSetting.dials(trio, for: camera("M", whiteBalance: "Kelvin")) == trio + [.kelvin])
    }

    @Test func keepsTheOrderWhenOneIsSwitchedOff() {
        let all: [CameraSetting] = [.quality, .whiteBalance, .drive, .metering]
        let start = CameraSetting.arranged(all, shown: [.drive, .quality])
        #expect(start == [.drive, .quality, .whiteBalance, .metering])
        #expect(CameraSetting.arranged(all, shown: [.quality], last: start) == start, "Switched off, and still in its place")
        #expect(CameraSetting.arranged(all, shown: [.quality, .drive], last: start) == [.quality, .drive, .whiteBalance, .metering], "Changed from elsewhere, as by Undo")
    }

    @Test func remembersTheOrderOfButtons() throws {
        var choices = ScreenChoices()
        choices.tiles = [.drive, .autoLighting, .quality]
        choices.dials = [.iso, .shutterSpeed]
        let read = try JSONDecoder().decode(ScreenChoices.self, from: JSONEncoder().encode(choices))
        #expect(read.tiles == choices.tiles && read.dials == choices.dials)
    }

    @Test func everySettingHasOnePlace() {
        #expect(Set(CameraSetting.forDials).isDisjoint(with: CameraSetting.forTiles))
        #expect(Set(CameraSetting.standardTiles).isSubset(of: CameraSetting.forTiles))
    }
}
