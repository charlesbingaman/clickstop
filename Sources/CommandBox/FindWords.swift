import Foundation

/// Turns "raw photos from yesterday over ISO 800" into what the library's search knows: "type:raw date:2026.12.25 iso>800".
enum FindWords {
    private static let photos = #"(?:photos?|pictures?|images?|shots?|files?)"#
    private static let numbers = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5"]

    /// Nil if it asks for no photos, or if any word of it is something else. Plain words, such as what is in the photo, are not for this.
    static func read(_ text: String, today: Date = .now) -> String? {
        var rest = " " + text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: #"[,?!]+"#, with: " ", options: .regularExpression) + " "
        // What the search knows as one thing, and nothing else in the app is called.
        if rest.range(of: #"^ (?:(?:show|find|check for|search|me|photos?|pictures?|with|for|all) )*(?:closed eyes|eyes closed|blinks|blinking) $"#, options: .regularExpression) != nil { return "closed eyes" }
        let hasVerb = rest.range(of: #"^ (show|find|search|list|filter|look for|only|display)\b"#, options: .regularExpression) != nil
        guard hasVerb || rest.range(of: "\\b(photos|pictures|images|shots|files|raws|jpe?gs)\\b", options: .regularExpression) != nil else { return nil }
        var found: [String] = []
        func take(_ pattern: String, _ term: ([String]) -> String?) {
            guard let regex = try? NSRegularExpression(pattern: #"(?<=\s)(?:"# + pattern + #")(?=\s)"#) else { return }
            while let match = regex.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)), let range = Range(match.range, in: rest) {
                let groups = (1..<max(match.numberOfRanges, 1)).map { Range(match.range(at: $0), in: rest).map { String(rest[$0]) } ?? "" }
                rest.replaceSubrange(range, with: " ")
                if let term = term(groups), !found.contains(term) { found.append(term) }
            }
        }
        let calendar = Calendar.current
        func date(_ back: Int, _ unit: Calendar.Component = .day) -> Date { calendar.date(byAdding: unit, value: -back, to: today) ?? today }
        func day(_ date: Date, _ parts: Int = 3, _ sign: String = ":") -> String {
            let day = calendar.dateComponents([.year, .month, .day], from: date)
            return "date\(sign)" + [String(day.year ?? 0), String(format: "%02d", day.month ?? 0), String(format: "%02d", day.day ?? 0)].prefix(parts).joined(separator: ".")
        }
        let above = "(?:over|above|higher than|more than|greater than)", below = "(?:under|below|lower than|less than)"
        take("(?:from |of |taken )*today(?:'s)?") { _ in day(today) }
        take("(?:from |of |taken )*yesterday(?:'s)?") { _ in day(date(1)) }
        take("(?:from |of |taken )*this month(?:'s)?") { _ in day(today, 2) }
        take("(?:from |of |taken )*this year(?:'s)?") { _ in day(today, 1) }
        take("(?:from |of |taken )*last month(?:'s)?") { _ in day(date(1, .month), 2) }
        take("(?:from |of |taken )*last year(?:'s)?") { _ in day(date(1, .year), 1) }
        take("(?:from |of |taken |in |during )*(this|last) week(?:'s)?") { words in
            guard let week = calendar.dateInterval(of: .weekOfYear, for: today)?.start else { return nil }
            func start(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: week) ?? week }
            return words[0] == "this" ? day(week, 3, ">=") : day(start(-7), 3, ">=") + " " + day(start(-1), 3, "<=")
        }
        take("(?:from |of |taken |in |during )*(?:the )?(?:last|past) (\\d{1,3}) days") { Int($0[0]).map { day(date($0 - 1), 3, ">=") } }
        take("(?:from |taken )*since yesterday") { _ in day(date(1), 3, ">=") }
        take("(?:from |on |taken )*(\\d{4})[.-](\\d\\d)[.-](\\d\\d)") { "date:\($0[0]).\($0[1]).\($0[2])" }
        take("(?:taken |with |at )*(?:\(above) iso|iso \(above)) ?(\\d+)") { "iso>\($0[0])" }
        take("(?:taken |with |at )*(?:\(below) iso|iso \(below)) ?(\\d+)") { "iso<\($0[0])" }
        take("(?:taken |with |at )*iso ?(\\d+)") { "iso:\($0[0])" }
        take("(?:taken |with |at )*f ?/? ?(\\d+(?:\\.\\d+)?)") { "f:\($0[0])" }
        take("(?:taken |with |at |on |the )*(\\d+) ?mm(?: lens)?") { "mm:\($0[0])" }
        let count = "(\\d|one|two|three|four|five)"
        func number(_ text: String) -> String { numbers[text] ?? text }
        take("(?:with |rated |of )*(?:at least|minimum) \(count) stars?") { "stars>=\(number($0[0]))" }
        take("(?:with |rated )*more than \(count) stars?") { "stars>\(number($0[0]))" }
        take("(?:with |rated )*\(count)\\+ ?stars?") { "stars>=\(number($0[0]))" }
        take("(?:with |rated |my )*\(count)[ -]?stars?(?: (?:or|and) (?:more|up|better|above|higher))") { "stars>=\(number($0[0]))" }
        take("(?:with |rated |my )*\(count)[ -]?stars?") { "stars:\(number($0[0]))" }
        take("(?:without|with no|no) (?:stars|rating|marks)|unrated|not rated|unjudged|unmarked") { _ in "is:unrated" }
        take("picks|picked|keepers|selects|flagged|favou?rites") { _ in "is:pick" }
        take("rejects|rejected") { _ in "is:reject" }
        take("unflagged") { _ in "is:unflagged" }
        take("(?:with |a )*(red|yellow|green|blue|purple) (?:labels?|labell?ed|mark)") { "color:\($0[0])" }
        take("(?:labell?ed|marked) (red|yellow|green|blue|purple)") { "color:\($0[0])" }
        take("raws|raw") { _ in "type:raw" }
        take("jpe?gs?") { _ in "type:jpeg" }
        guard !found.isEmpty else { return nil }
        // A file format alone can also be what the camera is to write: "only raw".
        if found.allSatisfy({ $0.hasPrefix("type:") }), rest.range(of: #"\b(files?|photos|pictures|images|shots)\b"#, options: .regularExpression) == nil, text.lowercased().range(of: "raws|jpe?gs", options: .regularExpression) == nil { return nil }
        let small: Set<String> = ["show", "find", "search", "for", "list", "filter", "by", "look", "only", "display", "me", "my", "all", "the", "with", "that", "are", "have", "of", "from", "taken", "and", "in", "at", "photo", "photos", "picture", "pictures", "image", "images", "shot", "shots", "file", "files", "a", "i", "please", "to", "just"]
        let others = rest.split(separator: " ").map(String.init).filter { !small.contains($0) }
        // "Find red dress with 4 stars": the rest is looked for in the photos, if it was surely about photos.
        guard others.isEmpty || rest.range(of: #"^ (find|search|look for|filter)\b"#, options: .regularExpression) != nil && others.count <= 6 else { return nil }
        return (others + found).joined(separator: " ")
    }
}
