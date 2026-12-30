import Foundation
import Words

/// Several photos from one press: a bracket, a focus stack or a timed exposure, once or
/// again and again, after a delay if wanted.
public struct SeriesPlan: Codable, Equatable, Sendable {
    public enum Shot: String, Codable, CaseIterable, Sendable {
        case single = "Single", bracket = "Bracket", stack = "Focus Stack", bulb = "Bulb"
    }

    public var shot = Shot.single
    /// Always odd, so that the middle photo has the exposure on the dials.
    public var bracketCount = 3
    /// What changes between the photos of a bracket. Nil takes the shutter speed where it can, because that leaves depth of
    /// field and noise alone, and compensation where the camera chooses the shutter speed.
    public var bracketSetting: CameraSetting?
    public var bracketStops = 1.0
    public var stackCount = 10
    public var stackStep = FocusStep.small
    /// How many steps lie between two photos of a stack.
    public var stackSpacing = 1
    public var stackDirection = FocusDirection.far
    public var bulbSeconds = 30.0

    /// Zero goes on until it is stopped.
    public var rounds = 1
    /// From the start of one round to the start of the next.
    public var interval = 5.0
    public var delay = 0.0
    /// Starts at a time of day instead of right away.
    public var schedule: SeriesSchedule?

    /// Which kinds of series file each round in a folder of its own.
    public var ownFolders: Set<Shot> = [.stack]

    public init() {}

    /// A saved plan can come from an older version, which did not have everything yet.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ standard: Value) -> Value { (try? values.decodeIfPresent(Value.self, forKey: key)) ?? standard }
        shot = read(.shot, shot)
        bracketCount = read(.bracketCount, bracketCount)
        bracketSetting = read(.bracketSetting, bracketSetting)
        bracketStops = read(.bracketStops, bracketStops)
        stackCount = read(.stackCount, stackCount)
        stackStep = read(.stackStep, stackStep)
        stackSpacing = read(.stackSpacing, stackSpacing)
        stackDirection = read(.stackDirection, stackDirection)
        bulbSeconds = read(.bulbSeconds, bulbSeconds)
        rounds = read(.rounds, rounds)
        interval = read(.interval, interval)
        delay = read(.delay, delay)
        schedule = read(.schedule, schedule)
        ownFolders = read(.ownFolders, ownFolders)
    }

    public var photosInRound: Int {
        switch shot {
        case .single, .bulb: 1
        case .bracket: bracketCount
        case .stack: stackCount
        }
    }

    /// Nil when it goes on until it is stopped.
    public var photos: Int? { rounds == 0 || schedule?.days.isEmpty == false ? nil : rounds * photosInRound }

    public var isJustOnePhoto: Bool { photos == 1 && shot == .single && delay == 0 && schedule == nil }

    /// In stops from the dials: the middle one first, as cameras do, then darker and brighter.
    public var bracketOffsets: [Double] {
        [0] + (1...max(1, bracketCount / 2)).flatMap { [-Double($0) * bracketStops, Double($0) * bracketStops] }
    }

    // MARK: Before it starts

    /// Roughly how long it takes, or nil without an end.
    public func duration(on status: CameraStatus) -> Double? {
        guard rounds > 0, schedule == nil else { return nil }
        let round = roundDuration(on: status)
        return delay + Double(rounds - 1) * max(interval, round) + round
    }

    /// A photo takes about half a second besides its exposure, and a focus step a fifth.
    func roundDuration(on status: CameraStatus) -> Double {
        let exposure = status.inUse(.shutterSpeed)?.amount ?? 0
        switch shot {
        case .single: return exposure + 0.5
        case .bulb: return bulbSeconds + 0.5
        case .stack: return Double(stackCount) * (exposure + 0.5 + 0.2 * Double(stackSpacing))
        case .bracket:
            guard let targets = try? bracket(on: status) else { return Double(bracketCount) * 0.7 }
            return targets.values.reduce(0) { $0 + (targets.setting == .shutterSpeed ? $1.amount ?? 0 : exposure) + 0.7 }
        }
    }

    /// What will go differently than planned, though it can start.
    public func warning(on status: CameraStatus) -> String? {
        guard rounds != 1 else { return nil }
        let round = roundDuration(on: status)
        guard round > interval else { return nil }
        func time(_ seconds: Double) -> String { "\(seconds.formatted(.number.precision(.fractionLength(0...1)))) s" }
        return loc("\(photosInRound == 1 ? loc("A photo") : loc("A round")) takes about \(time(round)), longer than the \(time(interval)) between two starts. ")
            + loc("Each one will start right after the last.")
    }

    /// Why this cannot start, in words for the photographer.
    public func problem(on status: CameraStatus) -> String? {
        switch shot {
        case .single: break
        case .bracket:
            do { _ = try bracket(on: status) } catch { return error.localizedDescription }
        case .stack:
            if !status.abilities.contains(.focusSteps) { return loc("This camera cannot move the lens from the computer.") }
            if status.values[.focusMode]?.name == "Manual", !status.movesLensOnManual { return loc("Switch the lens to AF, so that the camera can move it.") }
        case .bulb:
            if !status.abilities.contains(.bulb) { return loc("This camera cannot hold the shutter open from the computer.") }
        }
        if let photos, let left = status.photosLeft, photos > left { return loc("The card has room for only \(left) photos.") }
        return nil
    }

    struct Problem: LocalizedError { let errorDescription: String? }

    /// The values to go through.
    func bracket(on status: CameraStatus) throws -> (setting: CameraSetting, values: [SettingValue]) {
        for setting in bracketSetting.map({ [$0] }) ?? [.shutterSpeed, .exposureCompensation] {
            // In manual exposure, compensation does nothing.
            if setting == .exposureCompensation, status.isManual { continue }
            guard let offered = status.choices[setting], offered.count > 1, let now = status.values[setting],
                  let middle = now.stops(in: setting) else { continue }
            let values = bracketOffsets.compactMap { offset -> SettingValue? in
                if offset == 0 { return now }
                return offered.compactMap { value in value.stops(in: setting).map { (value, abs($0 - middle - offset)) } }
                    .filter { $0.1 < 0.25 }.min { $0.1 < $1.1 }?.0
            }
            if values.count == bracketOffsets.count { return (setting, values) }
        }
        if let bracketSetting {
            let name = [CameraSetting.aperture: "aperture", .iso: "ISO", .shutterSpeed: loc("shutter speed")][bracketSetting] ?? "value"
            throw Problem(errorDescription: status.isAutomatic(bracketSetting)
                ? loc("The camera chooses the \(name) itself in this shooting mode. Set it by hand first.")
                : loc("The bracket goes past what the camera and lens offer for the \(name)."))
        }
        throw Problem(errorDescription: status.isManual
            ? loc("The bracket goes past the camera's fastest or slowest shutter speed.")
            : loc("The bracket goes past what the camera offers in this shooting mode."))
    }
}

public struct SeriesProgress: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case shooting
        /// Until the next round or the first photo.
        case waiting(until: Date)
        /// The shutter is open.
        case exposing(until: Date)
    }

    public var phase = Phase.shooting
    /// Photos that the camera was told to take. The last one may not have worked.
    public var started = 0
    public var taken = 0
    public var total: Int?
    /// Photos that were taken although the camera could not focus.
    public var unfocused = 0

    public init(total: Int? = nil) { self.total = total }
}

/// Carries out a plan. Cancelling its task stops it after the photo that is being taken, and
/// in every case the camera gets its settings and the lens its place back.
public struct SeriesRunner: Sendable {
    let plan: SeriesPlan
    let camera: any RemoteCamera
    let autofocus: Bool
    let report: @Sendable (SeriesProgress) async -> Void

    public init(_ plan: SeriesPlan, on camera: any RemoteCamera, autofocus: Bool,
                report: @escaping @Sendable (SeriesProgress) async -> Void) {
        self.plan = plan
        self.camera = camera
        self.autofocus = autofocus
        self.report = report
    }

    public func run() async throws {
        var progress = SeriesProgress(total: plan.photos)
        guard let schedule = plan.schedule else {
            if plan.delay > 0 { try await wait(until: .now + .seconds(plan.delay), &progress) }
            return try await rounds(until: nil, &progress)
        }
        var last: Date?
        while let window = schedule.next(at: Date(), after: last) {
            let left = window.start.timeIntervalSinceNow
            if left > 0 { try await wait(until: .now + .seconds(left), &progress) }
            try await rounds(until: window.end, &progress)
            last = window.start
            if schedule.days.isEmpty { return }
        }
    }

    private func rounds(until end: Date?, _ progress: inout SeriesProgress) async throws {
        let began = ContinuousClock.now
        var round = 0
        while plan.rounds == 0 || round < plan.rounds {
            // Counted from the very start, so that small delays do not add up.
            let due = began + .seconds(plan.interval) * round
            if let end, Date() + max(0, (due - .now) / .seconds(1)) >= end { return }
            if due > .now { try await wait(until: due, &progress) }
            try Task.checkCancellation()
            progress.phase = .shooting
            await report(progress)
            switch plan.shot {
            case .single: try await take(&progress, autofocus: autofocus)
            case .bracket: try await bracket(&progress)
            case .stack: try await stack(&progress)
            case .bulb: try await bulb(&progress)
            }
            round += 1
        }
    }

    private func wait(until due: ContinuousClock.Instant, _ progress: inout SeriesProgress) async throws {
        progress.phase = .waiting(until: Date(timeIntervalSinceNow: (due - .now) / .seconds(1)))
        await report(progress)
        try await Task.sleep(until: due, clock: .continuous)
    }

    private func take(_ progress: inout SeriesProgress, autofocus: Bool) async throws {
        progress.started += 1
        await report(progress)
        do {
            try await fire(autofocus: autofocus)
        } catch CameraError.notFocused {
            // In a series, a soft photo is worth more than a gap.
            try await fire(autofocus: false)
            progress.unfocused += 1
        }
        progress.taken += 1
        await report(progress)
        // The camera takes no orders while the shutter is open.
        if let seconds = await camera.status.inUse(.shutterSpeed)?.amount, seconds > 0.1 { try await Task.sleep(for: .seconds(seconds)) }
    }

    /// The camera is busy while it writes to the card, so a refusal is worth another try.
    private func fire(autofocus: Bool) async throws {
        for _ in 0..<20 {
            do {
                return try await camera.takePhoto(autofocus: autofocus)
            } catch CameraError.refused {
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        try await camera.takePhoto(autofocus: autofocus)
    }

    private func bracket(_ progress: inout SeriesProgress) async throws {
        let (setting, values) = try plan.bracket(on: await camera.status)
        try await restoring {
            for (index, value) in values.enumerated() {
                try Task.checkCancellation()
                try await camera.setAndWait(setting, to: value)
                // Focusing again would shift the picture between the photos.
                try await take(&progress, autofocus: autofocus && index == 0)
            }
        } finally: { [camera] in
            try await camera.setAndWait(setting, to: values[0])
        }
    }

    private func stack(_ progress: inout SeriesProgress) async throws {
        var moved = 0
        do {
            for index in 0..<plan.stackCount {
                try Task.checkCancellation()
                if index > 0 {
                    for _ in 0..<plan.stackSpacing {
                        try await camera.moveFocus(plan.stackStep, plan.stackDirection)
                        moved += 1
                    }
                    // The lens needs a moment to come to rest.
                    try await Task.sleep(for: .milliseconds(150))
                }
                try await take(&progress, autofocus: false)
            }
        } catch {
            await returnLens(moved)
            throw error
        }
        await returnLens(moved)
    }

    private func returnLens(_ steps: Int) async {
        await Task { [camera, plan] in
            for _ in 0..<steps { try? await camera.moveFocus(plan.stackStep, plan.stackDirection.opposite) }
        }.value
    }

    private func bulb(_ progress: inout SeriesProgress) async throws {
        let mode = await camera.status.values[.mode]
        do { try await camera.setAndWait(.mode, to: SettingValue("Bulb")) } catch where !CameraError.isLinkLost(error) && !(error is CancellationError) {
            // It may have changed late, and only said so.
            if let mode, mode.name != "Bulb" { try? await camera.set(.mode, to: mode) }
            throw SeriesPlan.Problem(errorDescription: loc("The camera did not go to B. Set it to B on the camera itself, and start again."))
        }
        try await restoring {
            progress.started += 1
            await report(progress)
            do { try await camera.startBulb() } catch CameraError.notSupported {
                throw SeriesPlan.Problem(errorDescription: loc("This camera cannot hold the shutter open from the computer."))
            }
            let end = ContinuousClock.now + .seconds(plan.bulbSeconds)
            progress.phase = .exposing(until: Date(timeIntervalSinceNow: plan.bulbSeconds))
            await report(progress)
            // Stopping ends the exposure early, but the photo counts.
            try? await Task.sleep(until: end, clock: .continuous)
            try await Task { [camera] in try await camera.endBulb() }.value
            progress.taken += 1
            await report(progress)
            try Task.checkCancellation()
        } finally: { [camera] in
            if let mode { try await camera.setAndWait(.mode, to: mode) }
        }
    }

    /// Cleans up even when the series was stopped, which would otherwise stop the cleaning too.
    private func restoring(_ work: () async throws -> Void, finally clean: @escaping @Sendable () async throws -> Void) async throws {
        do {
            try await work()
        } catch {
            _ = await Task { try await clean() }.result
            throw error
        }
        try await Task { try await clean() }.value
    }
}
