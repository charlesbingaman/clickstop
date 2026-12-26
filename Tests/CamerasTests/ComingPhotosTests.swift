@testable import Cameras
import Testing

struct ComingPhotosTests {
    private let start = ContinuousClock.now
    private func status(shutter: Double = 0.008, drive: String = "Single") -> CameraStatus {
        var status = CameraStatus()
        status.values[.shutterSpeed] = SettingValue("", amount: shutter)
        status.values[.drive] = SettingValue(drive)
        return status
    }

    @Test func onlySingleShotsAreSingle() {
        func camera(_ drive: String) -> CameraStatus {
            var status = CameraStatus()
            status.values[.drive] = SettingValue(drive)
            return status
        }
        for drive in ["Single", "Single Silent"] { #expect(camera(drive).isSingle) }
        for drive in ["Continuous Low", "Continuous High+", "Timer 10 s", "Single Bracket 3 × 1.0", "Drive 99"] { #expect(!camera(drive).isSingle, "\(drive)") }
        #expect(CameraStatus().isSingle, "Not every camera says it")
    }

    @Test func nothingIsExpectedWithoutAPress() {
        #expect(!ComingPhotos().areExpected())
    }

    @Test func aPhotoIsExpectedUntilItIsAnnounced() {
        var coming = ComingPhotos()
        coming.pressed(on: status(), at: start)
        #expect(coming.areExpected(at: start + .seconds(2)))
        coming.arrived("A_0001.CR3", at: start + .seconds(2))
        // Its JPEG can follow, and counts as the same photo.
        #expect(coming.areExpected(at: start + .milliseconds(2400)))
        coming.arrived("A_0001.JPG", at: start + .milliseconds(2400))
        #expect(!coming.areExpected(at: start + .milliseconds(2950)))
    }

    @Test func aPairDoesNotCountAsTwoPhotos() {
        var coming = ComingPhotos()
        coming.pressed(on: status(), at: start)
        coming.pressed(on: status(), at: start + .milliseconds(300))
        coming.arrived("A_0001.CR3", at: start + .milliseconds(400))
        coming.arrived("A_0001.JPG", at: start + .milliseconds(410))
        #expect(coming.areExpected(at: start + .seconds(2)))
        coming.arrived("A_0002.CR3", at: start + .seconds(2))
        #expect(!coming.areExpected(at: start + .milliseconds(2600)))
    }

    @Test func aPhotoThatNeverComesIsNotWaitedForForever() {
        var coming = ComingPhotos()
        coming.pressed(on: status(), at: start)
        #expect(!coming.areExpected(at: start + .seconds(4)))
        // Nor does it count for the next one.
        coming.pressed(on: status(), at: start + .seconds(10))
        coming.arrived("A_0002.JPG", at: start + .seconds(10))
        #expect(!coming.areExpected(at: start + .seconds(11)))
    }

    @Test func aPressWithoutAPhotoIsNotWaitedFor() {
        var coming = ComingPhotos()
        coming.pressed(on: status(), at: start)
        coming.failed()
        #expect(!coming.areExpected(at: start + .milliseconds(10)))
    }

    @Test func longExposuresAndTheTimerGetMoreTime() {
        var slow = ComingPhotos(), timed = ComingPhotos(), bulb = ComingPhotos()
        slow.pressed(on: status(shutter: 20), at: start)
        #expect(slow.areExpected(at: start + .seconds(41)))
        timed.pressed(on: status(drive: "Timer 10 s"), at: start)
        #expect(timed.areExpected(at: start + .seconds(12)))
        bulb.pressed(on: status(), at: start)
        bulb.released(on: status(), exposure: 15, at: start + .seconds(15))
        #expect(bulb.areExpected(at: start + .seconds(40)))
    }
}
