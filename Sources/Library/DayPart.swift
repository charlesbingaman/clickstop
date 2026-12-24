import Foundation

/// The photos of one shoot on one day: what stands under one heading in the library, which goes by day and then by shoot.
public struct DayPart: Equatable, Sendable {
    public let shoot: ShootFolder
    /// As 2026-12-24.
    public let day: String
    /// At least one.
    public let photos: [PhotoRecord]

    /// A shoot has the day it is named after, also for photos taken after midnight. Folders from elsewhere have no day,
    /// so their photos are split by the day they were taken.
    public static func parts(_ photos: [PhotoRecord], of shoot: ShootFolder) -> [DayPart] {
        if photos.isEmpty { return [] }
        if let day = shoot.day { return [DayPart(shoot: shoot, day: day, photos: photos)] }
        var days: [String] = [], all: [String: [PhotoRecord]] = [:]
        for photo in photos {
            let day = photo.day
            if all[day] == nil { days.append(day) }
            all[day, default: []].append(photo)
        }
        return days.map { DayPart(shoot: shoot, day: $0, photos: all[$0]!) }
    }

    public enum Order: Sendable {
        case newest, oldest
        /// The newest day first, and its shoots as they come. For photos that are not in the order they were taken.
        case asListed
    }

    public static func sorted(_ parts: [DayPart], _ order: Order) -> [DayPart] {
        let times = parts.map { part in part.photos.map(\.date).reduce(into: (first: Date.distantFuture, last: Date.distantPast)) { $0 = (min($0.first, $1), max($0.last, $1)) } }
        return parts.indices.sorted { a, b in
            if parts[a].day != parts[b].day { return order == .oldest ? parts[a].day < parts[b].day : parts[a].day > parts[b].day }
            switch order {
            case .newest where times[a].last != times[b].last: return times[a].last > times[b].last
            case .oldest where times[a].first != times[b].first: return times[a].first < times[b].first
            default: return a < b
            }
        }.map { parts[$0] }
    }
}

extension PhotoRecord {
    private static let camera: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// The day it was taken, as 2026-12-24. The camera's clock is read as UTC; a file's date is the Mac's own time.
    public var day: String {
        let calendar = facts?.taken != nil ? Self.camera : Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
}
