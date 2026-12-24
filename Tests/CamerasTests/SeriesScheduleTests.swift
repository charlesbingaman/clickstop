import CameraSimulator
import CanonPTP
import Foundation
import Testing
@testable import Cameras

@Suite struct SeriesScheduleTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// December 24, 2026 is a Thursday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    @Test func runsOnceAtTheNextTime() {
        var schedule = SeriesSchedule()
        schedule.start = 6 * 60 + 30
        #expect(schedule.next(at: date(24, 5), in: calendar) == .init(start: date(24, 6, 30), end: nil))
        #expect(schedule.next(at: date(24, 7), in: calendar) == .init(start: date(25, 6, 30), end: nil))
    }

    @Test func joinsARunThatIsGoingOn() {
        var schedule = SeriesSchedule()
        (schedule.start, schedule.end) = (22 * 60, 4 * 60)
        #expect(schedule.next(at: date(24, 23), in: calendar) == .init(start: date(24, 22), end: date(25, 4)))
        // Past midnight it is still the run of the evening before.
        #expect(schedule.next(at: date(25, 3), in: calendar) == .init(start: date(24, 22), end: date(25, 4)))
        #expect(schedule.next(at: date(25, 3), after: date(24, 22), in: calendar) == .init(start: date(25, 22), end: date(26, 4)))
    }

    @Test func keepsToTheChosenDays() {
        var schedule = SeriesSchedule()
        schedule.days = [2, 5] // Monday and Thursday
        #expect(schedule.next(at: date(24, 5), in: calendar)?.start == date(24, 6))
        #expect(schedule.next(at: date(24, 7), in: calendar)?.start == date(28, 6))
        schedule.days = [5]
        #expect(schedule.next(at: date(24, 7), in: calendar)?.start == date(31, 6))
    }

    @Test func aSavedPlanFromBeforeStillOpens() throws {
        var plan = SeriesPlan()
        (plan.shot, plan.rounds, plan.schedule, plan.bracketSetting) = (.bracket, 7, SeriesSchedule(), .aperture)
        #expect(try JSONDecoder().decode(SeriesPlan.self, from: JSONEncoder().encode(plan)) == plan)
        let old = try JSONDecoder().decode(SeriesPlan.self, from: Data(#"{"shot":"Bracket","rounds":7}"#.utf8))
        #expect(old.shot == .bracket && old.rounds == 7 && old.schedule == nil && old.bracketCount == 3)
    }

    private func connect() async throws -> (SimulatedCamera, CameraSession) {
        let camera = SimulatedCamera(photo: Data([1]), frame: Data([2]))
        let session = CameraSession(transport: camera)
        try await session.open()
        return (camera, session)
    }

    @Test func bracketsTheAperture() async throws {
        let (camera, session) = try await connect()
        var plan = SeriesPlan()
        (plan.shot, plan.bracketSetting) = (.bracket, .aperture)
        let before = await camera.values[.aperture]
        try await SeriesRunner(plan, on: session, autofocus: false) { _ in }.run()
        let used = await camera.exposures.map { $0.values[.aperture]! }
        #expect(used.count == 3 && used[0] == before && used[1] > used[0] && used[2] < used[0], "\(used)")
        #expect(await camera.values[.aperture] == before)
        // Nineteen photos of three stops go past every lens.
        (plan.bracketCount, plan.bracketStops) = (19, 3)
        #expect(plan.problem(on: await session.status)?.contains("aperture") == true)
        await camera.change(.exposureMode, to: 1) // Tv
        try await session.pollEvents()
        #expect(plan.problem(on: await session.status)?.contains("by hand") == true)
    }

    @Test func warnsOfAnIntervalThatIsTooShort() async throws {
        let (_, session) = try await connect()
        var plan = SeriesPlan()
        (plan.shot, plan.bulbSeconds, plan.interval) = (.bulb, 30, 10)
        let status = await session.status
        #expect(plan.warning(on: status) == nil)
        plan.rounds = 5
        #expect(plan.warning(on: status) != nil)
        plan.interval = 40
        #expect(plan.warning(on: status) == nil)
    }

    @Test func endsAtItsTime() async throws {
        let (camera, session) = try await connect()
        var plan = SeriesPlan()
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = parts.hour! * 60 + parts.minute!
        var schedule = SeriesSchedule()
        // Going on since a minute ago, and over within two.
        (schedule.start, schedule.end) = ((now + 1439) % 1440, (now + 2) % 1440)
        (plan.rounds, plan.interval, plan.schedule) = (3, 200, schedule)
        try await SeriesRunner(plan, on: session, autofocus: false) { _ in }.run()
        #expect(await camera.exposures.count == 1)
    }
}
