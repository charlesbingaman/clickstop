import CameraSimulator
import Foundation
import Testing
@testable import SonyPTP

private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 7, count: 20_000) + Data([0xFF, 0xD9])

private func connected(_ body: SimulatedSony.Body = .a5100, _ prepare: (SimulatedSony) async -> Void = { _ in }) async throws -> (SimulatedSony, SonySession) {
    let camera = SimulatedSony(body, photo: jpeg, frame: jpeg)
    await prepare(camera)
    let session = SonySession(transport: camera)
    try await session.open()
    return (camera, session)
}

/// Waits for photos as the app does.
private func photos(_ count: Int, from session: SonySession) async throws -> [CameraObject] {
    var found: [CameraObject] = []
    for _ in 0..<400 where found.count < count {
        try await session.pollEvents()
        found += await session.takePendingObjects()
        try await Task.sleep(for: .milliseconds(5))
    }
    return found
}

private func bytes(of object: CameraObject, from session: SonySession) async throws -> Data {
    let received = Received()
    try await session.download(object) { received.add($0) }
    return received.data
}

private final class Received: @unchecked Sendable {
    private(set) var data = Data()
    func add(_ part: Data) { data.append(part) }
}

@Suite struct SonyReportTests {
    /// Two entries as an ILCE-6000 sends them, one with a list and one with a range, and one with signed numbers.
    @Test func readsTheCamerasLayout() throws {
        let bytes: [UInt8] = [3, 0, 0, 0, 0, 0, 0, 0,
                              0x04, 0x50, 2, 0, 1, 1, 2, 3, 2, 4, 0, 2, 3, 0x10, 0x13,
                              0x0D, 0xD2, 6, 0, 0, 2, 0xFF, 0xFF, 0xFF, 0xFF, 100, 0, 1, 0, 1, 0, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF, 1, 0, 0, 0,
                              0x10, 0x50, 3, 0, 0, 1, 0, 0, 0xD4, 0xFE, 2, 2, 0, 0x2C, 1, 0xD4, 0xFE]
        let report = try #require(SonyReport(Data(bytes)))
        #expect(report.isWhole)
        #expect(report.order == [0x5004, 0xD20D, 0x5010])
        #expect(report.entries[0x5004] == SonyEntry(type: 2, value: 3, choices: [2, 3, 0x10, 0x13]))
        #expect(report.entries[0xD20D]?.value == 0x10064)
        #expect(report.entries[0xD20D]?.state == .shown)
        #expect(report.entries[0xD20D]?.range?.high == 0xFFFF_FFFF)
        #expect(report.entries[0x5010]?.value == -300)
        #expect(report.entries[0x5010]?.choices == [300, -300])
        // The data can be a part of something larger.
        #expect(SonyReport((Data([9, 9]) + bytes).dropFirst(2)) == report)
    }

    @Test func keepsWhatCameBeforeABreak() throws {
        let whole: [UInt8] = [2, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x50, 2, 0, 1, 1, 2, 3, 0, 0x0D, 0xD2, 6, 0]
        let report = try #require(SonyReport(Data(whole)))
        #expect(!report.isWhole && report.order == [0x5004])
        #expect(SonyReport(Data([1, 0])) == nil)
        // No length may make it read past the end, or crash.
        for length in 0..<whole.count { _ = SonyReport(Data(whole.prefix(length))) }
        for place in 8..<whole.count {
            var broken = whole
            broken[place] = 0xFF
            _ = SonyReport(Data(broken))
        }
    }

    @Test func takesTheSecondListOfNewCameras() throws {
        let bytes: [UInt8] = [2, 0, 0, 0, 0, 0, 0, 0,
                              0x11, 0xD2, 2, 0, 1, 1, 1, 1, 2, 3, 0, 1, 2, 3, 2, 0, 1, 2,
                              0x18, 0xD2, 1, 0, 0, 2, 0xFF, 0xFF, 0]
        let report = try #require(SonyReport(Data(bytes)))
        #expect(report.isWhole)
        #expect(report.entries[0xD211]?.choices == [1, 2])
        #expect(report.entries[0xD218]?.value == -1)
    }

    @Test func readsWordsAndSkipsLists() throws {
        let bytes: [UInt8] = [3, 0, 0, 0, 0, 0, 0, 0,
                              1, 0xD0, 0xFF, 0xFF, 0, 1, 0, 3, 0x41, 0, 0x37, 0, 0, 0, 0,
                              2, 0xD0, 2, 0x40, 0, 1, 1, 0, 0, 0, 5, 2, 0, 0, 0, 6, 7, 0,
                              0x18, 0xD2, 1, 0, 0, 1, 0, 50, 0]
        let report = try #require(SonyReport(Data(bytes)))
        #expect(report.isWhole)
        #expect(report.entries[0xD001]?.text == "A7")
        #expect(report.entries[0xD218]?.value == 50)
    }
}

@Suite struct SonyValueTests {
    @Test func namesExposureLikeTheRestOfTheApp() {
        func name(_ code: Int64, _ property: SonyProperty) -> String? { SonyValue.value(code, of: property)?.name }
        #expect(name(1 << 16 | 125, .shutterSpeed) == "1/125")
        #expect(name(30 << 16 | 1, .shutterSpeed) == "30\"")
        #expect(name(300 << 16 | 10, .shutterSpeed) == "30\"")
        #expect(name(25 << 16 | 10, .shutterSpeed) == "2.5\"")
        #expect(name(1 << 16 | 1, .shutterSpeed) == "1\"")
        #expect(name(0, .shutterSpeed) == "Bulb")
        #expect(name(0xFFFF_FFFF, .shutterSpeed) == nil)
        #expect(name(280, .aperture) == "f/2.8" && name(800, .aperture) == "f/8" && name(0xFFFF, .aperture) == nil)
        #expect(name(0xFF_FFFF, .iso) == "Auto" && name(6400, .iso) == "6400" && name(1 << 24 | 400, .iso) == "400 Multi Shot")
        #expect(name(300, .exposureCompensation) == "+0.3" && name(-1700, .exposureCompensation) == "-1.7" && name(0, .exposureCompensation) == "0")
        #expect(name(2, .exposureCompensation) == nil)
        #expect(SonyValue.value(-700, of: .exposureCompensation)?.amount == -2.0 / 3)
    }

    @Test func readsBrackets() {
        #expect(SonyValue.value(0x8337, of: .drive)?.name == "Continuous Bracket 3 × 0.3")
        #expect(SonyValue.value(0x8511, of: .drive)?.name == "Continuous Bracket 5 × 1.0")
        #expect(SonyValue.value(0x8930, of: .drive)?.name == "Single Bracket 9 × 3.0")
    }

    @Test func putsRAWAndJPEGTogether() {
        #expect(SonyQuality(compression: 0x13, size: 1).name == "RAW + Large Fine")
        #expect(SonyQuality(compression: 0x10, size: 3).name == "RAW")
        #expect(SonyQuality(compression: 4, size: 2).name == "Medium Extra Fine JPEG")
        #expect(SonyQuality(format: 2, jpegQuality: 1, size: 1).name == "RAW + Large Extra Fine")
        for code in [2, 3, 4, 0x10, 0x13] as [Int64] { #expect(SonyQuality(compression: code, size: 1).compression == code) }
        for quality in 1...4 as ClosedRange<Int64> { #expect(SonyQuality(format: 3, jpegQuality: quality, size: 1).jpegQuality == quality) }
    }

    @Test func theDialLearnsWhatTheCameraHas() {
        var dial = SonyDial(.number, [100, 200, 300, 400, 500])
        #expect(dial.steps(from: 200, to: 500) == 3)
        dial.stepped(from: 200, to: 400)
        #expect(dial.values == [100, 200, 400, 500])
        dial.saw(450)
        #expect(dial.values == [100, 200, 400, 450, 500])
        dial.ended(at: 450, goingForward: true)
        #expect(dial.values == [100, 200, 400, 450])
        #expect(dial.steps(from: 100, to: 500) == 0)
        dial.forget()
        #expect(dial.values.count == 6)
        var speeds = SonyDial(.shutterSpeed, [0] + SonyValue.shutterSpeeds)
        speeds.saw(1 << 16 | 90)
        #expect(speeds.steps(from: 1 << 16 | 80, to: 1 << 16 | 100) == 2)
        #expect(speeds.steps(from: 30 << 16 | 1, to: 0) == -1)
    }
}

@Suite struct SonySessionTests {
    @Test func connectsAndDescribesAnOlderBody() async throws {
        let (_, session) = try await connected()
        let status = await session.status
        #expect(status.values[.mode]?.name == "M")
        #expect(status.values[.shutterSpeed]?.name == "1/125")
        #expect(status.values[.quality]?.name == "Large Fine JPEG")
        #expect(status.choices[.quality]?.map(\.name) == ["RAW + Large Fine", "RAW", "Large Fine JPEG", "Medium Fine JPEG", "Small Fine JPEG",
                                                         "Large Standard JPEG", "Medium Standard JPEG", "Small Standard JPEG",
                                                         "Large Light JPEG", "Medium Light JPEG", "Small Light JPEG"])
        #expect(status.choices[.shutterSpeed]?.first?.name == "Bulb" && status.choices[.shutterSpeed]?.last?.name == "1/4000")
        #expect(status.choices[.iso]?.first == .auto)
        #expect(status.choices[.exposureCompensation]?.first?.name == "-5.0")
        // Its mode is set on the camera.
        #expect(status.choices[.mode]?.isEmpty == true)
        #expect(status.choices[.focusMode]?.contains(SettingValue("Manual")) == true)
        #expect(status.battery == 67 && status.photosLeft == nil && !status.keepsPhotosOnCard)
        #expect(status.abilities == [.meter, .bulb, .movie])
        await session.close()
    }

    /// Word for word what an ILCE-5100 with firmware 3.0 answered, in Movie mode.
    @Test func readsARealA5100() throws {
        let report = try #require(SonyReport(SimulatedSony.realA5100))
        #expect(SimulatedSony.realA5100.count == 1011 && report.isWhole && report.order.count == 36)
        func now(_ property: SonyProperty) -> String? { report.entries[property.rawValue].flatMap { SonyValue.value($0.value, of: property)?.name } }
        #expect(now(.aperture) == "f/4" && now(.shutterSpeed) == "1/25" && now(.iso) == "Auto" && now(.mode) == "Movie P")
        #expect(now(.focusMode) == "AF-C" && now(.whiteBalance) == "Auto" && now(.exposureCompensation) == "0")
        #expect(report.entries[SonyProperty.battery.rawValue]?.value == 0)
        #expect(report.entries[SonyProperty.compression.rawValue]?.choices == [1, 2, 3, 0x10, 0x13, 0x20, 0x23])
        // It has no place for photos but the computer.
        #expect(report.entries[SonyProperty.destination.rawValue] == nil)
    }

    @Test func waitsUntilAnA5100KnowsItsOwnSettings() async throws {
        let (_, session) = try await connected { await $0.setEmptyReports(5) }
        #expect(await session.status.values[.iso]?.name == "400")
        #expect(await session.status.battery == 67)
    }

    /// As the real A5100 did. The command after a stall never gets to the camera, whichever it is.
    @Test func aStalledLiveViewSpoilsNothingElse() async throws {
        let (camera, session) = try await connected { await $0.setStallsLiveView(true) }
        try await session.startLiveView()
        let watching = Task {
            var refusals = 0
            while !Task.isCancelled {
                do { if try await session.liveFrame() != nil { return -1 } } catch CameraError.refused { refusals += 1 }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return refusals
        }
        for speed in ["1/250", "1/30", "1/125"] { try await session.setAndWait(.shutterSpeed, to: SettingValue(speed)) }
        try await session.setAndWait(.whiteBalance, to: SettingValue("Daylight"))
        try await session.takePhoto(autofocus: false)
        #expect(try await photos(1, from: session).count == 1)
        #expect(await camera.exposures.count == 1)
        try await Task.sleep(for: .seconds(2))
        watching.cancel()
        // The app is told, so that it can say why there is no picture.
        #expect(try await watching.value > 0)
        #expect(await session.stalls < 12)

        await camera.setStallsLiveView(false)
        try await session.startLiveView()
        #expect(try await session.liveFrame() != nil)
    }

    @Test func saysThatMovieModeHidesLiveViewAndGoesOnInAnother() async throws {
        let (camera, session) = try await connected { await $0.change(.mode, to: 0x8050) }
        try await session.startLiveView()
        var told: (any Error)?
        for _ in 0..<600 where told == nil {
            do { _ = try await session.liveFrame() } catch { told = error }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(told as? CameraError == .noLiveViewInMovieMode)
        // The real one stops answering when it is asked there.
        #expect(await session.stalls == 0)
        await camera.change(.mode, to: 1)
        try await session.read()
        // It has no picture in the first moments.
        var frame: LiveFrame?
        for _ in 0..<200 where frame == nil {
            frame = try await session.liveFrame()
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(frame != nil)
    }

<<<<<<< HEAD
    @Test func zoomsAPowerZoomLensAndNeverLeavesItRunning() async throws {
        let (camera, session) = try await connected(.lr1)
        #expect(await session.status.abilities.contains(.powerZoom))
        try await session.zoomLens(.closer)
        try await session.zoomLens(.stop)
        try await session.zoomLens(.wider)
        await session.close()
        #expect(await camera.zoomRuns == [1, 0, -1, 0])
        let (_, older) = try await connected()
        #expect(await !older.status.abilities.contains(.powerZoom))
        await #expect(throws: CameraError.notSupported) { try await older.zoomLens(.closer) }
    }

=======
>>>>>>> origin/main
    /// The A5100 closes the file format for some seconds after a photo, and names its metering in two ways.
    @Test func waitsForWhatTheCameraClosesAfterAPhoto() async throws {
        let (_, session) = try await connected()
        try await session.takePhoto(autofocus: false)
        #expect(await session.status.choices[.quality]?.isEmpty == false)
        try await session.set(.quality, to: SettingValue("RAW"))
        #expect(await session.status.values[.quality]?.name == "RAW")
        let began = ContinuousClock.now
        try await session.set(.metering, to: SettingValue("Center-Weighted"))
        #expect(ContinuousClock.now - began < .seconds(2))
        #expect(await session.status.values[.metering]?.name == "Center-Weighted")
        #expect(await session.status.choices[.focusMode]?.contains(SettingValue("Manual Reverse")) == false)
    }

    @Test func aStallBehindAnEarlierProgramDoesNotStopTheConnection() async throws {
        let (camera, _) = try await connected { await $0.setStallsLiveView(true) }
        _ = try? await camera.send(PTPOperation.getObject, [SonyObject.liveView], payload: nil)
        let next = SonySession(transport: camera)
        try await next.open()
        #expect(await next.status.values[.mode]?.name == "M")
    }

    @Test func anEarlyEmptyAnswerIsAskedAgain() async throws {
        let (_, session) = try await connected { camera in await camera.fail(SonyOperation.connect, with: [PTPResponse.deviceBusy, PTPResponse.deviceBusy]) }
        #expect(await !session.status.values.isEmpty)
    }

    @Test func saysThatItIsNotOnPCRemote() async throws {
        await #expect(throws: CameraError.wrongConnection) { try await connected { await $0.fail(SonyOperation.connect, with: [PTPResponse.operationNotSupported]) } }
    }

    // MARK: Settings

    @Test func turnsTheDialsOfAnOlderBody() async throws {
        let (camera, session) = try await connected()
        for (setting, name) in [(CameraSetting.shutterSpeed, "1/1000"), (.shutterSpeed, "2.5\""), (.aperture, "f/11"), (.iso, "Auto"), (.iso, "3200"),
                                (.exposureCompensation, "-1.3"), (.exposureCompensation, "+2.0")] {
            try await session.set(setting, to: SettingValue(name))
            #expect(await session.status.values[setting]?.name == name)
        }
        #expect(await camera.value(.shutterSpeed) == 25 << 16 | 10)
        #expect(await camera.value(.iso) == 3200)
    }

    @Test func turnsADialThatTakesOneStepAtATime() async throws {
        let (_, session) = try await connected { camera in
            await camera.setTakesManySteps(false)
            await camera.setTurnTime(.milliseconds(3))
        }
        try await session.set(.shutterSpeed, to: SettingValue("1/500"))
        try await session.set(.aperture, to: SettingValue("f/4"))
        #expect(await session.status.values[.shutterSpeed]?.name == "1/500")
        #expect(await session.status.values[.aperture]?.name == "f/4")
    }

    /// The camera lists ISO 25 and 102400 for all bodies, and this lens ends at f/3.5.
    @Test func findsOutWhereADialEnds() async throws {
        let (_, session) = try await connected()
        await #expect(throws: CameraError.notTaken(.aperture, SettingValue("f/1.4"))) { try await session.set(.aperture, to: SettingValue("f/1.4")) }
        #expect(await session.status.values[.aperture]?.name == "f/3.5")
        #expect(await session.status.choices[.aperture]?.first?.name == "f/3.5")
        await #expect(throws: CameraError.self) { try await session.set(.iso, to: SettingValue("25")) }
        try await session.set(.iso, to: SettingValue("100"))
        #expect(await session.status.choices[.iso]?.contains(SettingValue("25")) == false)
        #expect(await session.status.choices[.iso]?.contains(SettingValue("100")) == true)
    }

    @Test func aNewerWishReplacesTheOneOnItsWay() async throws {
        let (_, session) = try await connected { await $0.setTakesManySteps(false) }
        async let first: Void = session.set(.shutterSpeed, to: SettingValue("1/4000"))
        try await Task.sleep(for: .milliseconds(60))
        try await session.set(.shutterSpeed, to: SettingValue("1/60"))
        try await first
        #expect(await session.status.values[.shutterSpeed]?.name == "1/60")
    }

    @Test func givesWordsDirectly() async throws {
        let (camera, session) = try await connected()
        try await session.setAndWait(.quality, to: SettingValue("RAW + Large Fine"))
        try await session.setAndWait(.quality, to: SettingValue("Small Standard JPEG"))
        #expect(await camera.value(.compression) == 2)
        #expect(await camera.value(.imageSize) == 3)
        try await session.setAndWait(.whiteBalance, to: SettingValue("Kelvin"))
        try await session.setAndWait(.kelvin, to: SettingValue("4300 K"))
        try await session.setAndWait(.focusMode, to: SettingValue("Manual"))
        try await session.setAndWait(.drive, to: SettingValue("Continuous Low"))
        #expect(await session.status.isContinuous)
    }

    @Test func whatTheCameraChoosesIsShownAndCannotBeSet() async throws {
        let (camera, session) = try await connected()
        await camera.change(.mode, to: 3)
        try await Task.sleep(for: .milliseconds(110))
        try await session.pollEvents()
        let status = await session.status
        #expect(status.isAutomatic(.shutterSpeed) && !status.isAutomatic(.aperture))
        #expect(status.inUse(.shutterSpeed)?.name == "1/100")
        #expect(status.choices[.shutterSpeed]?.isEmpty == true)
        #expect(!status.isUnmeasured)
    }

    // MARK: Photos

    @Test func takesAPhotoAndKeepsItUntilItIsStored() async throws {
        let (camera, session) = try await connected()
        try await session.takePhoto(autofocus: true)
        let photo = try #require(try await photos(1, from: session).first)
        #expect(photo.fileName == "DSC00001.JPG" && photo.isHeldForHost)
        #expect(await camera.memory.isEmpty)
        // As often as someone asks, for example after the disk was full.
        #expect(try await bytes(of: photo, from: session) == jpeg)
        #expect(try await bytes(of: photo, from: session) == jpeg)
        #expect(await session.stillHas(photo))
        await session.confirmStored(photo)
        #expect(await !session.stillHas(photo))
        #expect(await !camera.hasCrashed)
    }

    @Test func fetchesRAWAndJPEGAndPhotosFromTheCamerasButton() async throws {
        let (camera, session) = try await connected()
        try await session.set(.quality, to: SettingValue("RAW + Large Fine"))
        await camera.pressButton()
        await camera.pressButton()
        let found = try await photos(4, from: session)
        #expect(found.map(\.fileName) == ["DSC00001.ARW", "DSC00001.JPG", "DSC00002.ARW", "DSC00002.JPG"])
        #expect(Set(found.map(\.handle)).count == 4)
        #expect(await !camera.hasCrashed)
    }

    /// Several parts of the app ask at once, and a photo may be asked for only while it is there.
    @Test func neverAsksForAPhotoThatIsNotThere() async throws {
        let (camera, session) = try await connected()
        try await session.set(.drive, to: SettingValue("Continuous High"))
        try await session.holdShutter(autofocus: true)
        let found = try await withThrowingTaskGroup(of: [CameraObject].self) { group in
            for _ in 0..<4 {
                group.addTask {
                    var found: [CameraObject] = []
                    for _ in 0..<150 {
                        try await session.pollEvents()
                        _ = try await session.liveFrame()
                        found += await session.takePendingObjects()
                        try await Task.sleep(for: .milliseconds(4))
                    }
                    return found
                }
            }
            try await Task.sleep(for: .milliseconds(400))
            await session.letGo()
            return try await group.reduce(into: []) { $0 += $1 }
        }
        #expect(await !camera.hasCrashed)
        #expect(await camera.exposures.count == found.count)
        #expect(found.count > 2)
        #expect(Set(found.map(\.fileName)).count == found.count)
    }

    @Test func doesNotFireWithoutFocus() async throws {
        let (camera, session) = try await connected { await $0.setCanFocus(false) }
        await #expect(throws: CameraError.notFocused) { try await session.takePhoto(autofocus: true) }
        #expect(await camera.exposures.isEmpty)
        // Without focusing it goes to manual focus for the photo.
        try await session.takePhoto(autofocus: false)
        #expect(await camera.exposures.first?[SonyProperty.focusMode.rawValue] == 1)
        #expect(try await photos(1, from: session).count == 1)
        await session.close()
        #expect(await camera.value(.focusMode) == 2)
    }

    @Test func keepsTheShutterOpenOnBulb() async throws {
        let (camera, session) = try await connected()
        await #expect(throws: CameraError.notSupported) { try await session.startBulb() }
        try await session.setAndWait(.mode, to: SettingValue("Bulb"))
        #expect(await session.status.values[.shutterSpeed]?.name == "Bulb")
        try await session.startBulb()
        #expect(await camera.isBulbOpen)
        try await session.endBulb()
        #expect(await !camera.isBulbOpen)
        #expect(try await photos(1, from: session).count == 1)
        try await session.setAndWait(.mode, to: SettingValue("M"))
        #expect(await session.status.values[.shutterSpeed]?.name == "1/125")
    }

    @Test func recordsMovies() async throws {
        let (_, session) = try await connected()
        try await session.startMovie()
        #expect(await session.status.isRecording)
        try await session.stopMovie()
        #expect(await !session.status.isRecording)
    }

    @Test func showsLiveView() async throws {
        let (_, session) = try await connected()
        try await session.startLiveView()
        var frames = 0
        for _ in 0..<30 {
            if let frame = try await session.liveFrame() {
                #expect(frame.jpeg == jpeg)
                frames += 1
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(frames > 2)
    }

    // MARK: The cable

    @Test func aPhotoSurvivesALostCable() async throws {
        let (camera, session) = try await connected()
        try await session.takePhoto(autofocus: true)
        let photo = try #require(try await photos(1, from: session).first)
        await camera.setUnplugged(true)
        await #expect(throws: CameraError.disconnected) { try await session.read() }
        // It can still be stored without the camera, and by the next connection too.
        #expect(try await bytes(of: photo, from: session) == jpeg)
        await camera.setUnplugged(false)
        let next = SonySession(transport: camera, following: session)
        try await next.open()
        #expect(await next.stillHas(photo))
        #expect(try await bytes(of: photo, from: next) == jpeg)
        try await next.takePhoto(autofocus: true)
        let second = try #require(try await photos(1, from: next).first)
        #expect(second.handle != photo.handle)
    }

    @Test func aFailedAttemptToConnectLosesNoPhoto() async throws {
        let (camera, session) = try await connected()
        try await session.takePhoto(autofocus: true)
        let photo = try #require(try await photos(1, from: session).first)
        await camera.setUnplugged(true)
        await #expect(throws: CameraError.disconnected) { try await SonySession(transport: camera, following: session).open() }
        #expect(await session.isHere(photo))
        await camera.setUnplugged(false)
        let next = SonySession(transport: camera, following: session)
        try await next.open()
        #expect(try await bytes(of: photo, from: next) == jpeg)
    }

    @Test func aHeldShutterIsLetGoAfterALostCable() async throws {
        let (camera, session) = try await connected()
        try await session.set(.drive, to: SettingValue("Continuous High"))
        try await session.holdShutter(autofocus: true)
        await camera.setUnplugged(true)
        await session.letGo()
        await camera.setUnplugged(false)
        let next = SonySession(transport: camera, following: session)
        try await next.open()
        let taken = await camera.exposures.count
        try await Task.sleep(for: .milliseconds(250))
        #expect(await camera.exposures.count == taken)
    }

    @Test func surviveManyLostCables() async throws {
        let camera = SimulatedSony(photo: jpeg, frame: jpeg)
        var last: SonySession?, stored = 0
        for round in 0..<20 {
            let session = SonySession(transport: camera, following: last)
            try await session.open()
            let kept = await session.takePendingObjects()
            try await session.takePhoto(autofocus: round % 2 == 0)
            // Out at any moment: before the photo is ready, while it is copied, or after.
            try await Task.sleep(for: .milliseconds(round * 8))
            try? await session.pollEvents()
            for photo in kept + (await session.takePendingObjects()) {
                #expect(try await bytes(of: photo, from: session) == jpeg)
                await session.confirmStored(photo)
                stored += 1
            }
            await camera.setUnplugged(true)
            try? await session.pollEvents()
            await camera.setUnplugged(false)
            last = session
        }
        #expect(await !camera.hasCrashed)
        #expect(stored > 5)
    }

    // MARK: Newer bodies

    @Test func givesANewerBodyItsValuesDirectly() async throws {
        let (camera, session) = try await connected(.lr1)
        let status = await session.status
        #expect(status.choices[.mode]?.map(\.name) == ["M", "Av", "Tv", "P"])
        #expect(status.values[.quality]?.name == "RAW + Large Fine")
        #expect(status.abilities == [.meter, .bulb, .movie, .focusSteps, .focusPoint, .powerZoom])
        // Photos go to the card too, so that none exists only once.
        #expect(await camera.value(.destination) == 0x11)
        #expect(status.keepsPhotosOnCard && status.photosLeft == 1234)
        try await session.setAndWait(.shutterSpeed, to: SettingValue("1/8000"))
        try await session.setAndWait(.exposureCompensation, to: SettingValue("-0.7"))
        try await session.setAndWait(.mode, to: SettingValue("Av"))
        try await session.setAndWait(.quality, to: SettingValue("Medium Extra Fine JPEG"))
        #expect(await camera.value(.jpegQuality) == 1)
        #expect(!(await camera.calls).contains(0x1010))
        await session.close()
        // As it was before.
        #expect(await camera.value(.destination) == 1)
    }

    @Test func aPhotoOnTheCardIsNotOnlyHere() async throws {
        let (camera, session) = try await connected(.lr1)
        try await session.setAndWait(.quality, to: SettingValue("RAW"))
        try await session.takePhoto(autofocus: true)
        let photo = try #require(try await photos(1, from: session).first)
        #expect(!photo.isHeldForHost && photo.fileName == "DSC00001.ARW")
        #expect(await camera.card == ["DSC00001.ARW"])
    }

    @Test func focusesAtAPlaceAndMovesTheLens() async throws {
        let (camera, session) = try await connected(.lr1)
        #expect(try await session.focus(at: CGPoint(x: 0.25, y: 0.75)) == .focused)
        let place = try #require(await camera.focusPlace)
        #expect(abs(place.x - 0.25) < 0.01 && abs(place.y - 0.75) < 0.01)
        try await session.moveFocus(.large, .far)
        try await session.moveFocus(.small, .near)
        #expect(await camera.lens == 6)
        await session.close()
        #expect(await camera.value(.focusMode) == 2)
    }

    // MARK: What must never happen

    @Test func noCommandCanEraseACard() {
        // Known codes that format a card, in Sony's older, newer and pocket cameras.
        let erasing: [UInt16] = [0xD2CA, 0xD2E2, 0xD61C, 0x100B, 0x100F]
        #expect(SonyControl.allCases.allSatisfy { !erasing.contains($0.rawValue) })
        #expect(SonyProperty.allCases.allSatisfy { !erasing.contains($0.rawValue) })
    }

    @Test func theCardIsNeverAskedFor() async throws {
        let (camera, session) = try await connected()
        await #expect(throws: CameraError.cardHidden) { try await session.contents() }
        #expect(await !camera.calls.contains { (0x1004...0x1007).contains($0) })
    }
}
