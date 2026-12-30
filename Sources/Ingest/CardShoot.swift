import Cameras
import Foundation
import Words

/// The camera's clock. See `CardFile.taken` for why it runs on GMT here.
public enum CameraClock {
    public static let zone = TimeZone(secondsFromGMT: 0)!
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }()

    /// As a shoot keeps its day: 2026-12-24.
    public static func day(of date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func hour(of date: Date) -> Int { calendar.component(.hour, from: date) }

    /// This Mac's clock, read the way the camera's is.
    public static var now: Date { Date().addingTimeInterval(Double(TimeZone.current.secondsFromGMT())) }

    /// The same clock reading in this Mac's time zone, for a file's date in Finder.
    public static func local(_ date: Date) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return Calendar(identifier: .gregorian).date(from: parts) ?? date
    }
}

/// One press of the shutter: a RAW and its JPEG belong together.
public struct CardShot: Identifiable, Equatable, Sendable {
    public private(set) var files: [CardFile]

    public var id: UInt32 { files[0].id }
    public var taken: Date { files[0].taken }
    public var size: Int { files.reduce(0) { $0 + $1.size } }
    public var isMovie: Bool { files[0].isMovie }
    public var name: String { (files[0].name as NSString).deletingPathExtension }

    /// - Parameter files: oldest first, as `CardContents` gives them.
    public static func shots(from files: [CardFile]) -> [CardShot] {
        var shots: [CardShot] = []
        var newest: [String: Int] = [:]
        for file in files {
            let name = file.name as NSString
            // A camera starts again at 0001 after 9999, so the time has to agree as well.
            if let index = newest[name.deletingPathExtension], file.taken.timeIntervalSince(shots[index].taken) <= 2,
               !shots[index].files.contains(where: { ($0.name as NSString).pathExtension == name.pathExtension }) {
                shots[index].files.append(file)
            } else {
                newest[name.deletingPathExtension] = shots.count
                shots.append(CardShot(files: [file]))
            }
        }
        return shots
    }
}

/// Photos taken in one go, which probably belong in one folder.
public struct CardShoot: Identifiable, Equatable, Sendable {
    public let shots: [CardShot]

    /// Stays the same when the end of the shoot changes, so a typed name stays with it.
    public var id: UInt32 { shots[0].id }
    public var start: Date { shots[0].taken }
    public var end: Date { shots[shots.count - 1].taken }
    /// A shoot that runs past midnight belongs to the day it began.
    public var day: String { CameraClock.day(of: start) }
    public var size: Int { shots.reduce(0) { $0 + $1.size } }

    public static let hour: TimeInterval = 3600

    /// Splits photos wherever the camera rested for long enough, and overnight.
    /// - Parameters:
    ///   - pause: how long a rest has to be to start a new shoot. Nil splits by day only.
    ///   - joined: shots that must not begin a shoot, although a rest comes before them.
    ///   - split: shots that must begin a shoot.
    public static func shoots(from shots: [CardShot], pause: TimeInterval?,
                              joined: Set<UInt32> = [], split: Set<UInt32> = []) -> [CardShoot] {
        var groups: [[CardShot]] = []
        for shot in shots {
            guard let first = groups.last?.first, let previous = groups.last?.last else {
                groups.append([shot])
                continue
            }
            let rest = shot.taken.timeIntervalSince(previous.taken)
            // A party that goes on past midnight is still one shoot.
            let isNextDay = rest >= hour && CameraClock.day(of: shot.taken) != CameraClock.day(of: first.taken)
            let hasRested = pause.map { rest >= $0 } ?? false
            if split.contains(shot.id) || ((isNextDay || hasRested) && !joined.contains(shot.id)) {
                groups.append([shot])
            } else {
                groups[groups.count - 1].append(shot)
            }
        }
        return groups.map(CardShoot.init)
    }

    /// Names to use until the photographer types a better one, such as "Morning". Two shoots of
    /// one day never get the same name, because they would end up in the same folder.
    public static func suggestedNames(for shoots: [CardShoot]) -> [UInt32: String] {
        var used: [String: Int] = [:]
        var names: [UInt32: String] = [:]
        for shoot in shoots {
            let name = shoot.timeOfDay
            let count = used[shoot.day + name, default: 0] + 1
            used[shoot.day + name] = count
            names[shoot.id] = count == 1 ? name : "\(name) \(count)"
        }
        return names
    }

    private var timeOfDay: String {
        if end.timeIntervalSince(start) > 7 * Self.hour { return loc("Whole day") }
        switch CameraClock.hour(of: start.addingTimeInterval(end.timeIntervalSince(start) / 2)) {
        case 5..<12: return loc("Morning")
        case 12..<17: return loc("Afternoon")
        case 17..<22: return loc("Evening")
        default: return loc("Night")
        }
    }
}
