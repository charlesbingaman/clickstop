import Cameras
import Testing

/// When compensation changes a photo, and when a camera would only keep it.
@Suite struct CompensationTests {
    private func camera(_ mode: String?, iso: String = "100", offers: Bool = true) -> CameraStatus {
        var camera = CameraStatus()
        camera.values = [.shutterSpeed: SettingValue("1/125", amount: 1 / 125), .aperture: SettingValue("f/5.6", amount: 5.6),
                         .iso: SettingValue(iso, amount: Double(iso)), .exposureCompensation: SettingValue("0", amount: 0)]
        camera.values[.mode] = mode.map { SettingValue($0) }
        for setting in CameraStatus.exposure { camera.choices[setting] = [camera.values[setting]!] }
        if offers { camera.choices[.exposureCompensation] = [SettingValue("0", amount: 0), SettingValue("+1", amount: 1)] }
        return camera
    }

    @Test(arguments: ["P", "Tv", "Av", "Fv"]) func countsWhereTheCameraChooses(mode: String) {
        #expect(camera(mode).usesCompensation && !camera(mode).ignoresCompensation && camera(mode).canTurn(.exposureCompensation))
    }

    @Test func countsInManualOnlyWithAutoISO() {
        let fixed = camera("M"), auto = camera("M", iso: "Auto")
        #expect(!fixed.usesCompensation && fixed.ignoresCompensation && !fixed.canTurn(.exposureCompensation) && fixed.canTurn(.iso))
        #expect(auto.usesCompensation && !auto.ignoresCompensation && auto.canTurn(.exposureCompensation))
        #expect(camera("Bulb", iso: "Auto").ignoresCompensation)
    }

    /// Without choices the camera sets it itself, and the dial already says so.
    @Test func leavesFullAutomaticModesAlone() {
        var full = camera("A+", offers: false)
        for setting in CameraStatus.exposure { full.choices[setting] = [] }
        #expect(!full.usesCompensation && !full.ignoresCompensation && !full.canTurn(.exposureCompensation))
        var own = camera("C1")
        own.choices[.shutterSpeed] = []
        #expect(own.usesCompensation)
        #expect(!CameraStatus().usesCompensation && !CameraStatus().ignoresCompensation, "No camera")
    }
}
