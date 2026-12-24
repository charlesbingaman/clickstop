import Foundation

/// When a series runs, by the clock on the wall.
public struct SeriesSchedule: Codable, Equatable, Sendable {
    /// In minutes after midnight.
    public var start = 6 * 60
    /// Nil goes on until all photos are taken. An end before the start is on the next day.
    public var end: Int?
    /// From 1 for Sunday to 7, as the calendar counts them. Without any, it runs once.
    public var days: Set<Int> = []

    public init() {}

    public struct Window: Equatable, Sendable {
        public let start: Date
        public let end: Date?
    }

    /// The run that is going on now, or else the next one.
    /// - Parameter last: the start of the run that is done already.
    public func next(at now: Date, after last: Date? = nil, in calendar: Calendar = .current) -> Window? {
        func date(_ minutes: Int, on day: Date) -> Date? {
            // A time that a change of the clocks leaves out moves on to the next one there is.
            calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
        }
        let today = calendar.startOfDay(for: now)
        for offset in -1...8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  days.isEmpty || days.contains(calendar.component(.weekday, from: day)),
                  let from = date(start, on: day) else { continue }
            if let last, from <= last { continue }
            guard let end else {
                if from > now { return Window(start: from, end: nil) }
                continue
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day),
                  let until = date(end, on: end <= start ? nextDay : day) else { continue }
            if until > now { return Window(start: from, end: until) }
        }
        return nil
    }

    /// The days of a week, beginning with the one the calendar begins with.
    public static func week(in calendar: Calendar = .current) -> [Int] { (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 } }

    /// "6:00", or as the Mac writes it.
    public static func name(of minutes: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}
