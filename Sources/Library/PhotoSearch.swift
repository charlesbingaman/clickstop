import Foundation
import Shoots

/// Which photos to show.
public struct PhotoFilter: Codable, Equatable, Sendable {
    public enum Flag: String, Codable, CaseIterable, Sendable {
        case pick = "Picks", unflagged = "Unflagged", reject = "Rejected"
    }
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case any = "All Types", raw = "RAW", picture = "JPEG or HEIF", both = "RAW + JPEG"
    }

    /// Several may be on. None means that flags do not matter.
    public var flags: Set<Flag> = []
    public var minimumStars = 0
    public var colors: Set<PhotoMarks.Color> = []
    /// Neither a flag nor stars: still to be judged.
    public var onlyUnrated = false
    public var kind = Kind.any
    public var set: String?
    public var camera: String?
    public var lens: String?
    public var onlyWithRemarks = false
    public var text = ""

    public init() {}

    public var isEmpty: Bool { self == PhotoFilter() }
    /// Whether it needs what the camera wrote, which has to be read from the photos first.
    public var needsFacts: Bool { camera != nil || lens != nil || SearchText(text).needsFacts }

    /// - Parameter text: what was typed, if it has been read already. That is worth it for many photos.
    public func matches(_ photo: PhotoRecord, marks: PhotoMarks, in shoot: ShootFolder?, remarks: [PhotoCheck.Remark] = [], words: SearchWords? = nil, text read: SearchText? = nil) -> Bool {
        if !flags.isEmpty, !flags.contains(marks.flag == .pick ? .pick : marks.flag == .reject ? .reject : .unflagged) { return false }
        if marks.stars < minimumStars { return false }
        if !colors.isEmpty, !(marks.color.map(colors.contains) ?? false) { return false }
        if onlyUnrated, marks.flag != nil || marks.stars > 0 { return false }
        switch kind {
        case .any: break
        case .raw: if !photo.hasRaw { return false }
        case .picture: if !photo.hasPicture { return false }
        case .both: if !photo.hasRaw || !photo.hasPicture { return false }
        }
        if let set, shoot?.set(of: photo.id) != set { return false }
        if let camera, photo.facts?.camera != camera { return false }
        if let lens, photo.facts?.lens != lens { return false }
        if onlyWithRemarks, remarks.isEmpty { return false }
        return text.isEmpty || (read ?? SearchText(text)).matches(photo, marks: marks, in: shoot, words: words)
    }
}

/// What was typed in the search field. Plain words are looked for in names, shoots, sets, cameras, lenses and in what
/// the Mac saw in the photo: "red dress, laughing, looking left".
/// "iso>800", "f<4", "mm:35-85", "stars>=3", "is:pick", "color:red", "type:raw", "date:2026.12", "lens:50", "camera:r5", "name:0012"
/// and "-word" narrow it down.
public struct SearchText: Sendable {
    private enum Term: Sendable {
        case word(String)
        case detail(Detail, String)
        case number(Quantity, ClosedRange<Double>)
        case flag(PhotoMarks.Flag?)
        case unrated
        case color(PhotoMarks.Color)
        case type(String)
        case date(String)
        /// "red dress"
        case colored(Set<String>, Set<String>, typed: String)
        case looking(Set<PhotoDescription.Gaze>)
        case people(Int)
        case closedEyes
    }

    private enum Detail: String, Sendable {
        case name, camera, lens, shoot, set
    }

    private enum Quantity: String, Sendable {
        case iso, f, mm, stars, shutter = "s"
    }

    private var terms: [(term: Term, isWanted: Bool)] = []

    public init(_ text: String) {
        var pieces = Self.pieces(text)[...]
        while let piece = pieces.popFirst() {
            if let (term, count) = Self.seen([piece] + pieces) {
                terms.append((term, !piece.hasPrefix("-")))
                pieces = pieces.dropFirst(count - 1)
                continue
            }
            let isWanted = !piece.hasPrefix("-") || piece.count == 1
            let word = isWanted ? piece : String(piece.dropFirst())
            // "iso>" is on its way to "iso>800". Until then it hides nothing.
            if Self.isUnfinished(word) { continue }
            terms.append((Self.term(word) ?? .word(word), isWanted))
        }
        // "A cup with a handle" is about the cup and the handle.
        let big = terms.filter { term, _ in if case .word(let word) = term { !SearchWords.small.contains(word.lowercased()) } else { true } }
        if !big.isEmpty { terms = big }
        meanings = terms.map { term, _ in if case .word(let word) = term { SearchWords.meanings(of: word) } else { [] } }
    }

    /// For the plain words, in the same order as the terms.
    private var meanings: [Set<String>] = []

    /// Whether it asks for something that only shows in the picture.
    public var needsWords: Bool {
        terms.contains { term, _ in
            switch term {
            case .word, .colored, .looking, .people, .closedEyes: true
            default: false
            }
        }
    }

    /// Several words that mean one thing, and how many there are.
    private static func seen(_ pieces: [String]) -> (Term, Int)? {
        let words = pieces.prefix(4).map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.-")) }
        if ["looking", "facing", "turned"].contains(words[0]), words.count > 1 {
            // "looking to the left", "facing the camera"
            let rest = words.dropFirst().enumerated().first { !["to", "the", "at", "straight", "into"].contains($0.element) }
            let gazes: [String: Set<PhotoDescription.Gaze>] = ["left": [.left], "right": [.right], "up": [.up], "down": [.down], "camera": [.camera], "away": [.left, .right, .up, .down], "sideways": [.left, .right]]
            if let rest, let gaze = gazes[rest.element] { return (.looking(gaze), rest.offset + 2) }
        }
        if words.count > 1, words.prefix(2).contains("closed") || words.prefix(2).contains("shut"), words.prefix(2).contains("eyes") { return (.closedEyes, 2) }
        if words.count > 1, words[1] == "people" || words[1] == "persons" || words[1] == "faces",
           let number = Int(words[0]) ?? ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8][words[0]] { return (.people(number), 2) }
        // A comma after the color keeps the two apart: "red, dress".
        if words.count > 1, SearchWords.colors.contains(words[0]), !pieces[0].hasSuffix(","), words[1].count > 2, words[1].allSatisfy(\.isLetter), !SearchWords.small.contains(words[1]) {
            return (.colored(SearchWords.meanings(of: words[0]), SearchWords.meanings(of: words[1]), typed: words[1]), 2)
        }
        return nil
    }

    public var needsFacts: Bool {
        terms.contains { term, _ in
            switch term {
            case .word, .date, .colored: return true
            case .detail(let detail, _): return detail == .camera || detail == .lens
            case .number(let quantity, _): return quantity != .stars
            default: return false
            }
        }
    }

    /// Words apart, except in quotation marks, also in the middle as in lens:"RF 50".
    private static func pieces(_ text: String) -> [String] {
        var pieces = [""], isQuoted = false
        for character in text {
            if "\"\u{201C}\u{201D}".contains(character) {
                isQuoted.toggle()
            } else if character.isWhitespace, !isQuoted {
                pieces.append("")
            } else {
                pieces[pieces.count - 1].append(character)
            }
        }
        return pieces.filter { !$0.isEmpty }
    }

    private static func isUnfinished(_ word: String) -> Bool {
        guard let sign = word.firstIndex(where: { ":<>=".contains($0) }), word[sign...].allSatisfy({ ":<>=".contains($0) }) else { return false }
        let name = word[..<sign].lowercased()
        return ["is", "color", "label", "type", "date", "day", "star"].contains(name) || Quantity(rawValue: name) != nil || Detail(rawValue: name) != nil
    }

    private static func term(_ word: String) -> Term? {
        guard let sign = word.firstIndex(where: { ":<>=".contains($0) }), sign > word.startIndex else { return nil }
        let name = word[..<sign].lowercased()
        let mark = word[sign...].prefix { ":<>=".contains($0) }
        let value = String(word[sign...].dropFirst(mark.count)).lowercased()
        guard !value.isEmpty else { return nil }
        switch name {
        case "is":
            switch value {
            case "pick", "picked": return .flag(.pick)
            case "reject", "rejected": return .flag(.reject)
            case "unflagged": return .flag(nil)
            case "unrated": return .unrated
            default: return nil
            }
        case "color", "label": return PhotoMarks.Color(rawValue: value).map(Term.color)
        case "type": return .type(value)
        case "date", "day": return .date(value.replacingOccurrences(of: ".", with: "-"))
        case "star": return Self.quantity(.stars, String(mark), value)
        case _ where Detail(rawValue: name) != nil: return mark == ":" || mark == "=" ? Detail(rawValue: name).map { .detail($0, value) } : nil
        default: return Quantity(rawValue: name).flatMap { Self.quantity($0, String(mark), value) }
        }
    }

    private static func quantity(_ quantity: Quantity, _ mark: String, _ text: String) -> Term? {
        func number(_ text: some StringProtocol) -> Double? {
            let parts = text.replacingOccurrences(of: "f/", with: "").split(separator: "/").compactMap { Double($0) }
            return parts.count == 2 && parts[1] != 0 ? parts[0] / parts[1] : parts.count == 1 ? parts[0] : nil
        }
        let ends = text.split(separator: "-").map { number($0) }
        guard let first = ends.first ?? nil, let last = ends.last ?? nil else { return nil }
        // Written values are rounded, so f/1.8 has to find 1.796.
        let slack = 0.02
        switch mark {
        case ">": return .number(quantity, (first * (1 + slack)).nextUp...Double.infinity)
        case ">=": return .number(quantity, first * (1 - slack)...Double.infinity)
        case "<": return .number(quantity, -Double.infinity...(first * (1 - slack)).nextDown)
        case "<=": return .number(quantity, -Double.infinity...first * (1 + slack))
        default: return .number(quantity, min(first, last) * (1 - slack)...max(first, last) * (1 + slack))
        }
    }

    public func matches(_ photo: PhotoRecord, marks: PhotoMarks, in shoot: ShootFolder?, words: SearchWords? = nil) -> Bool {
        terms.indices.allSatisfy { index in
            let term = terms[index].term
            return (Self.fits(term, photo, marks, shoot) || words.map { shows(term, meanings[index], isLast: index == terms.count - 1, $0) } ?? false) == terms[index].isWanted
        }
    }

    /// Whether it can be seen in the photo.
    private func shows(_ term: Term, _ meanings: Set<String>, isLast: Bool, _ words: SearchWords) -> Bool {
        switch term {
        case .word(let word):
            // The last word may still be on its way: "laug".
            return words.has(meanings) || isLast && word.count > 2 && words.has(start: word.lowercased())
        case .colored(let color, let thing, let typed):
            return words.has(color, on: thing) || isLast && words.has(color) && !words.has(thing) && words.has(start: typed)
        case .looking(let gazes): return !words.gazes.isDisjoint(with: gazes)
        case .people(let count): return words.faces == count
        case .closedEyes: return words.hasClosedEyes
        default: return false
        }
    }

    private static func fits(_ term: Term, _ photo: PhotoRecord, _ marks: PhotoMarks, _ shoot: ShootFolder?) -> Bool {
        func text(_ detail: Detail) -> String? {
            switch detail {
            case .name: photo.name
            case .camera: photo.facts?.camera
            case .lens: photo.facts?.lens
            case .shoot: shoot?.name
            case .set: shoot?.set(of: photo.id)
            }
        }
        func has(_ detail: Detail, _ word: String) -> Bool {
            text(detail)?.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        switch term {
        case .word(let word):
            let word = word.trimmingCharacters(in: CharacterSet(charactersIn: ","))
            return [Detail.name, .shoot, .set, .camera, .lens].contains { has($0, word) }
        case .detail(let detail, let word): return has(detail, word)
        case .number(let quantity, let range):
            let value: Double?
            switch quantity {
            case .iso: value = photo.facts?.iso.map(Double.init)
            case .f: value = photo.facts?.aperture
            case .mm: value = photo.facts?.focalLength
            case .stars: value = Double(marks.stars)
            case .shutter: value = photo.facts?.shutter
            }
            return value.map(range.contains) ?? false
        case .flag(let flag): return marks.flag == flag
        case .unrated: return marks.flag == nil && marks.stars == 0
        case .color(let color): return marks.color == color
        case .type(let type):
            if type == "raw" { return photo.hasRaw }
            return photo.files.contains { $0.pathExtension.lowercased() == (type == "jpeg" ? "jpg" : type) || $0.pathExtension.lowercased() == type }
        case .colored(let color, _, let typed):
            // A shoot or set can be called "Red dress".
            return [Detail.name, .shoot, .set].contains { detail in color.contains { has(detail, $0) } && has(detail, typed) }
        case .looking, .people, .closedEyes: return false
        case .date(let date):
            return Self.day(of: photo).hasPrefix(date) || shoot?.day?.hasPrefix(date) == true
        }
    }

    private static func day(of photo: PhotoRecord) -> String {
        var calendar = Calendar(identifier: .gregorian)
        // The camera's clock is read as UTC; a file's date is the Mac's own time.
        if photo.facts?.taken != nil { calendar.timeZone = TimeZone(identifier: "UTC")! }
        let parts = calendar.dateComponents([.year, .month, .day], from: photo.date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
}
