import CameraSimulator
import CanonPTP
import Foundation
import Testing
@testable import Cameras

private func connect(hasBulbCommand: Bool = true) async throws -> (SimulatedCamera, CameraSession) {
    let camera = SimulatedCamera(photo: Data([1]), frame: Data([2]), hasBulbCommand: hasBulbCommand)
    let session = CameraSession(transport: camera)
    try await session.open()
    return (camera, session)
}

private func names(_ camera: SimulatedCamera, _ property: CanonProperty) async -> [UInt32?] {
    await camera.exposures.map { $0.values[property] }
}

private actor Reports {
    var all: [SeriesProgress] = []
    func add(_ progress: SeriesProgress) { all.append(progress) }
}

/// A shared test machine can stall for seconds, which says nothing about the code. So one
/// punctual run out of five is enough, while everything else has to hold in each.
private func punctually(_ run: () async throws -> Bool) async throws {
    for _ in 0..<5 where try await run() { return }
    Issue.record("Late in every run")
}

@Suite struct SeriesTests {
    @Test func bracketsAroundTheDials() async throws {
        let (camera, session) = try await connect()
        var plan = SeriesPlan()
        plan.shot = .bracket
        plan.bracketCount = 3
        #expect(plan.bracketOffsets == [0, -1, 1])
        #expect(plan.problem(on: await session.status) == nil)
        let reports = Reports()
        try await SeriesRunner(plan, on: session, autofocus: true) { await reports.add($0) }.run()
        // 1/125, 1/250, 1/60, and back.
        #expect(await names(camera, .shutterSpeed) == [0x70, 0x78, 0x68])
        #expect(await camera.values[.shutterSpeed] == 0x70)
        #expect(await reports.all.last?.taken == 3)
        let focused = await camera.calls.filter { $0.operation == CanonOperation.releaseOn && $0.parameters[0] == 2 }.map { $0.parameters[1] }
        #expect(focused == [0, 1, 1])

        // The simulated camera goes no slower than 1/60.
        plan.bracketStops = 2
        #expect(plan.problem(on: await session.status)?.contains("shutter speed") == true)

        // Aperture priority: the camera picks the speed, so compensation does the work.
        try await session.setAndWait(.mode, to: SettingValue("Av"))
        plan.bracketStops = 1
        try await SeriesRunner(plan, on: session, autofocus: false) { _ in }.run()
        #expect(await names(camera, .exposureCompensation).suffix(3) == [0, 0xF8, 0x08])
        #expect(await camera.values[.exposureCompensation] == 0)
    }

    @Test func stacksAndPutsTheLensBack() async throws {
        let (camera, session) = try await connect()
        var plan = SeriesPlan()
        plan.shot = .stack
        plan.stackCount = 4
        plan.stackStep = .medium
        plan.stackSpacing = 2
        try await SeriesRunner(plan, on: session, autofocus: true) { _ in }.run()
        #expect(await camera.exposures.map(\.lens) == [100, 108, 116, 124])
        #expect(await camera.lens == 100)
    }

    @Test func stoppingPutsEverythingBack() async throws {
        let (camera, session) = try await connect()
        var plan = SeriesPlan()
        plan.shot = .stack
        plan.stackCount = 50
        let run = Task { [plan] in try await SeriesRunner(plan, on: session, autofocus: false) { _ in }.run() }
        while await camera.exposures.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(await camera.exposures.count < 6)
        #expect(await camera.lens == 100)
    }

    /// Without the command for it, as on an EOS R5, the button is held.
    @Test(arguments: [true, false]) func bulbStaysOpenAsLongAsAsked(hasCommand: Bool) async throws {
        let (camera, session) = try await connect(hasBulbCommand: hasCommand)
        var plan = SeriesPlan()
        plan.shot = .bulb
        plan.bulbSeconds = 0.4
        try await punctually {
            try await SeriesRunner(plan, on: session, autofocus: false) { _ in }.run()
            let open = try #require(await camera.lastBulb)
            #expect(open >= .milliseconds(390))
            return open < .milliseconds(700)
        }
        let taken = await camera.exposures.count
        #expect(await camera.values[.exposureMode] == 3)

        // Stopped early, the shutter closes at once.
        plan.bulbSeconds = 60
        let run = Task { [plan] in try await SeriesRunner(plan, on: session, autofocus: false) { _ in }.run() }
        while await camera.isBulbOpen == false { try await Task.sleep(for: .milliseconds(10)) }
        run.cancel()
        _ = await run.result
        #expect(await camera.isBulbOpen == false)
        #expect(await camera.exposures.count == taken + 1)
        #expect(await camera.values[.exposureMode] == 3)
    }

    @Test(arguments: [true, false]) func aLongExposureNeverStaysOpen(hasCommand: Bool) async throws {
        // Closed when the app leaves the camera.
        let (camera, session) = try await connect(hasBulbCommand: hasCommand)
        try await session.setAndWait(.mode, to: SettingValue("Bulb"))
        try await session.startBulb()
        #expect(await camera.isBulbOpen)
        await session.close()
        #expect(await camera.isBulbOpen == false)

        // Closed when the camera is back after the connection was lost.
        let lost = CameraSession(transport: camera)
        try await lost.open()
        try await lost.setAndWait(.mode, to: SettingValue("Bulb"))
        try await lost.startBulb()
        let next = CameraSession(transport: camera, following: lost)
        try await next.open()
        #expect(await camera.isBulbOpen == false)
        #expect(await camera.exposures.count == 2)
    }

    /// The button must not be held in another mode: the camera would fire on and on.
    @Test func holdsTheButtonOnlyOnB() async throws {
        let (camera, session) = try await connect(hasBulbCommand: false)
        #expect(await session.status.abilities.contains(.bulb))
        await #expect(throws: CameraError.notSupported) { try await session.startBulb() }
        #expect(await camera.exposures.isEmpty)
        #expect(await camera.isBulbOpen == false)
    }

    @Test func intervalKeepsTime() async throws {
        let (camera, session) = try await connect()
        var plan = SeriesPlan()
        plan.rounds = 4
        plan.interval = 0.3
        plan.delay = 0.2
        try await punctually {
            let before = await camera.exposures.count, began = ContinuousClock.now
            try await SeriesRunner(plan, on: session, autofocus: false) { _ in }.run()
            let late = await camera.exposures.dropFirst(before).enumerated().map { index, exposure in
                (exposure.time - began) / .seconds(1) - 0.2 - 0.3 * Double(index)
            }
            #expect(late.count == 4)
            #expect(late.allSatisfy { $0 > -0.01 })
            return late.allSatisfy { $0 < 0.12 }
        }
    }

    @Test func goesOnWhenTheCameraCannotFocusOrIsBusy() async throws {
        let (camera, session) = try await connect()
        let busy = PTPResponse.deviceBusy
        await camera.fail(CanonOperation.releaseOn, with: [PTPResponse.ok] + Array(repeating: busy, count: 21))
        let reports = Reports()
        try await SeriesRunner(SeriesPlan(), on: session, autofocus: true) { await reports.add($0) }.run()
        #expect(await camera.exposures.count == 1)
        #expect(await reports.all.last?.unfocused == 1)
    }

    @Test func tellsWhatItWillTake() async throws {
        let (camera, session) = try await connect()
        var status = await session.status
        var plan = SeriesPlan()
        plan.rounds = 10
        plan.interval = 60
        plan.delay = 10
        #expect(plan.photos == 10)
        #expect(abs((plan.duration(on: status) ?? 0) - 550.5) < 0.1)
        plan.rounds = 2000
        #expect(plan.problem(on: status) == "The card has room for only 999 photos.")
        plan.rounds = 0
        #expect(plan.photos == nil && plan.duration(on: status) == nil)
        plan.shot = .stack
        await camera.change(.focusMode, to: 3)
        try await session.pollEvents()
        status = await session.status
        #expect(plan.problem(on: status)?.contains("AF") == true)
    }

    @Test func nearestValueOnAnotherCamera() {
        let speeds = [SettingValue("1/60", amount: 1 / 60), SettingValue("1/125", amount: 1 / 125)]
        #expect(speeds.closest(to: SettingValue("1/100", amount: 1 / 100), in: .shutterSpeed)?.name == "1/125")
        #expect(speeds.closest(to: SettingValue("Auto"), in: .shutterSpeed) == nil)
        #expect([SettingValue("Daylight")].closest(to: SettingValue("Daylight"), in: .whiteBalance)?.name == "Daylight")
    }
}


struct NeutralTests {
    private let choices = stride(from: 2500, through: 10000, by: 100).map { SettingValue("\($0) K", amount: Double($0)) }

    @Test(arguments: [2500.0, 3200, 5600, 9950])
    func findsTheTemperature(_ light: Double) async throws {
        var tries = 0
        let found = try await NeutralSearch.run(choices) { value in
            tries += 1
            return log2(value.amount! / light)
        }
        #expect(abs((found?.amount ?? 0) - light) <= 50 && tries <= 7)
    }

    @Test func tellsWarmFromCold() {
        #expect(NeutralSearch.warmth(red: 120, green: 120, blue: 120) == 0)
        #expect(NeutralSearch.warmth(red: 140, green: 120, blue: 100)! > 0)
        #expect(NeutralSearch.warmth(red: 255, green: 255, blue: 240) == nil && NeutralSearch.warmth(red: 4, green: 4, blue: 4) == nil)
    }
}

struct RecallTests {
    @Test func bringsSavedSettingsBack() async throws {
        let (camera, session) = try await connect()
        try await session.setAndWait(.whiteBalance, to: SettingValue("Kelvin"))
        try await session.setAndWait(.kelvin, to: SettingValue("6000 K", amount: 6000))
        try await session.setAndWait(.shutterSpeed, to: SettingValue("1/250", amount: 1 / 250))
        let saved = CameraRecall.values(of: await session.status)
        #expect(saved[.kelvin]?.amount == 6000 && saved[.shutterSpeed]?.name == "1/250")

        for (setting, value) in [(CameraSetting.whiteBalance, SettingValue("Daylight")), (.shutterSpeed, SettingValue("1/60", amount: 1 / 60))] {
            try await session.setAndWait(setting, to: value)
        }
        #expect(CameraRecall.values(of: await session.status)[.kelvin] == nil)
        #expect(try await CameraRecall.apply(saved, to: session) == [])
        let now = await camera.values
        #expect(now[.shutterSpeed] == 0x78 && now[.kelvin] == 6000)
    }

    @Test func tellsWhatDidNotFit() async throws {
        let (camera, session) = try await connect()
        // Another camera had a faster shutter and a picture style of its own.
        let missed = try await CameraRecall.apply([.shutterSpeed: SettingValue("1/16000", amount: 1 / 16000),
                                                   .pictureStyle: SettingValue("Velvet")], to: session)
        #expect(missed == [.pictureStyle, .shutterSpeed])
        #expect(await camera.values[.shutterSpeed] == 0x80)
    }
}
