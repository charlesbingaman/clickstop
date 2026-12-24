import Foundation

/// A number as people say it to a camera: "five point six", "one two-fiftieth", "sixteen hundred", "one twenty-five".
struct SpokenNumber: Equatable {
    var value: Double
    /// "a 250th" or "1/250": one part of the number.
    var isPart = false
    /// How many words it took.
    var words: Int

    private static let ones: [String: Int] = [
        "zero": 0, "oh": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]
    private static let tens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    private static let parts: [String: String] = [
        "half": "two", "third": "three", "thirds": "three", "quarter": "four", "fourth": "four", "fifth": "five", "sixth": "six", "eighth": "eight",
        "tenth": "ten", "twelfth": "twelve", "fifteenth": "fifteen", "twentieth": "twenty", "twenty-fifth": "twenty-five", "thirtieth": "thirty",
        "fortieth": "forty", "fiftieth": "fifty", "sixtieth": "sixty", "eightieth": "eighty", "hundredth": "hundred", "thousandth": "thousand",
    ]

    /// The number at the start of these words, as long as it goes.
    init?(_ all: ArraySlice<String>) {
        guard let first = all.first else { return nil }
        // "1/250", "1/250th"
        let halves = first.split(separator: "/", omittingEmptySubsequences: false)
        if halves.count == 2, let over = Double(halves[0]), let under = Double(Self.withoutEnding(String(halves[1]))), under > 0 {
            (value, isPart, words) = (over / under, true, 1)
            return
        }
        guard var whole = Self.whole(all) else { return nil }
        let rest = all.dropFirst(whole.words)
        if ["over", "by"].contains(rest.first ?? ""), let under = Self.whole(rest.dropFirst()), under.value > 0 {
            // "one over two hundred"
            (value, isPart, words) = (whole.value / under.value, true, whole.words + 1 + under.words)
            return
        }
        if ["point", "dot"].contains(rest.first ?? "") {
            // "five point six", "one point two five"
            var digits = "", used = 1
            for word in rest.dropFirst() {
                guard let digit = Self.ones[word] ?? Int(word), (0...9).contains(digit) else { break }
                digits += "\(digit)"
                used += 1
            }
            if let part = Double("0." + digits), !digits.isEmpty { whole = SpokenNumber(value: whole.value + part, words: whole.words + used) }
        }
        self = whole
    }

    init(value: Double, isPart: Bool = false, words: Int) { (self.value, self.isPart, self.words) = (value, isPart, words) }

    private static func withoutEnding(_ word: String) -> String {
        for ending in ["ths", "th", "rds", "rd", "nds", "nd", "st"] where word.hasSuffix(ending) && word.first?.isNumber == true { return String(word.dropLast(ending.count)) }
        return word
    }

    private static func whole(_ all: ArraySlice<String>) -> SpokenNumber? {
        guard let first = all.first else { return nil }
        let bare = withoutEnding(first)
        if let value = Double(bare.replacingOccurrences(of: ",", with: "")), value.isFinite {
            // "250th" alone is a part; "1 250th" is one of them.
            if bare != first { return SpokenNumber(value: value > 0 ? 1 / value : 0, isPart: value > 0, words: 1) }
            if let next = all.dropFirst().first, withoutEnding(next) != next, let under = Double(withoutEnding(next)), under > 0 {
                return SpokenNumber(value: value / under, isPart: true, words: 2)
            }
            if value <= 4, let next = all.dropFirst().first, let under = parts[next].flatMap({ ones[$0].map(Double.init) }) {
                return SpokenNumber(value: value / under, isPart: true, words: 2)
            }
            return SpokenNumber(value: value, words: 1)
        }
        return spelled(all)
    }

    /// Groups of up to two digits are read one after the other, as in "one | twenty-five" or "fifty-six | hundred".
    private static func spelled(_ all: ArraySlice<String>) -> SpokenNumber? {
        var groups: [Double] = [], used = 0, isPart = false, isTens = false
        loop: for word in all {
            var pieces = word.split(separator: "-").map(String.init)
            if let last = pieces.last, parts[last] != nil || parts[word] != nil, !groups.isEmpty || pieces.count > 1 {
                isPart = true
                pieces = pieces.dropLast() + (parts[last]?.split(separator: "-").map(String.init) ?? [])
            }
            for piece in pieces {
                if let one = ones[piece] {
                    if isTens, one < 10, one > 0 { groups[groups.count - 1] += Double(one) } else { groups.append(Double(one)) }
                    isTens = false
                } else if let ten = tens[piece] {
                    groups.append(Double(ten))
                    isTens = true
                } else if piece == "hundred" || piece == "thousand" {
                    let size = piece == "hundred" ? 100.0 : 1000
                    if isPart, groups == [1] { groups.append(size) } else { groups = groups.isEmpty ? [size] : groups.dropLast() + [groups.last! * size] }
                    isTens = false
                } else {
                    break loop
                }
            }
            used += 1
            if isPart { break }
        }
        guard used > 0 else { return nil }
        if isPart {
            // "one two-fiftieth", "one one-twenty-fifth": the first word counts the parts.
            guard groups.count > 1, let over = groups.first else { return nil }
            let under = joined(Array(groups.dropFirst()))
            return under > 0 ? SpokenNumber(value: over / under, isPart: true, words: used) : nil
        }
        return SpokenNumber(value: joined(groups), words: used)
    }

    /// "one | twenty-five" is 125, "two thousand | five hundred" is 2500, "sixteen | hundred" was done before.
    private static func joined(_ groups: [Double]) -> Double {
        groups.reduce(0) { sum, group in
            if sum >= 100, sum.truncatingRemainder(dividingBy: 100) == 0, group < 100 || sum >= 1000 && group < 1000 { return sum + group }
            return group < 10 ? sum * 10 + group : group < 100 ? sum * 100 + group : sum * 1000 + group
        }
    }
}
