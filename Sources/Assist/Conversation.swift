import Foundation

/// One word as the Mac wrote it down, and when it was said, in seconds of sound since the microphone went on.
public struct HeardWord: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(_ text: String, _ start: Double, _ end: Double) { (self.text, self.start, self.end) = (text, start, end) }
}

/// Decides which of the heard words are orders for the app, and hands out each order once.
///
/// The words of a sentence arrive again and again while someone speaks, each time a little corrected, and up to two seconds
/// after they were said. The Mac's own answers arrive in the same way. So every word is judged by the time it was said, and not
/// by the time it arrives: what the Mac said itself is dropped, and what was carried out is not carried out again.
public struct Conversation: Sendable {
    /// What to do about the words.
    public struct Result: Equatable, Sendable {
        /// What is being said to the app, to show it. Empty if it was talk.
        public var shown = ""
        /// To carry out now, in this order.
        public var commands: [SpokenCommand] = []
        /// Words that are no command, though they were said to the app.
        public var unclear: [String] = []
        /// Whether the name was said.
        public var isNamed = false
        /// Whether it was meant for the app, by the name or because it goes on after a command.
        public var isMeant = false
        /// Whether there may be more to do if nothing else is said for a while.
        public var isWaiting = false
        /// It would have been a command, if the name had been said.
        public var lacksName = false
    }

    public var name: String
    /// Whether a command begins with the name.
    public var needsName: Bool
    /// Whether the app is carrying something out, so that "stop" is meant for it.
    public var isBusy = false

    /// What the Mac said, and when.
    private struct Speech {
        let words: Set<String>
        let start: Double
        var end: Double?

        /// If nobody told the end, it is over after as long as it can take.
        var last: Double { end ?? start + 3 + Double(words.count) }
    }

    /// The room goes on sounding for a moment, and wireless speakers play later.
    static let echo = 0.4
    /// After a command, the next one needs no name for so long.
    static let pause = 5.0
    /// But not without an end: talk that happens to sound like commands must not keep it going.
    static let longest = 15.0

    private var speeches: [Speech] = []
    private var heard: [HeardWord] = []
    /// What was carried out of the sentence that is still being said.
    private var done: [SpokenCommand] = []
    /// The end of the last finished sentence.
    private var finished = -1.0
    private var named = -100.0
    private var awakeUntil = -100.0
    /// Until then it is more of the same sentence, and as surely meant for the app.
    private var continuesUntil = -100.0
    /// "Camera, aperture", and then a pause to think.
    private var open: (words: [SpokenGrammar.Word], end: Double)?

    public init(name: String, needsName: Bool) { (self.name, self.needsName) = (name, needsName) }

    // MARK: The Mac's own voice

    /// The Mac begins to say something.
    public mutating func speaks(_ words: String, at time: Double) {
        isSilent(at: time)
        speeches = speeches.suffix(5) + [Speech(words: Set(SpokenGrammar.words(in: words).map(\.text)), start: time)]
    }

    /// It has finished, or was interrupted.
    public mutating func isSilent(at time: Double) {
        guard let last = speeches.last, last.end == nil else { return }
        speeches[speeches.count - 1].end = max(time, last.start)
        // Who listened to the answer goes on after it.
        if awakeUntil >= last.start { awakeUntil = max(awakeUntil, min(time + Self.pause, named + Self.longest)) }
    }

    /// A word lasts until the next one begins, pauses included, and before the end of a sentence the times are only rough.
    /// So it is the Mac's own as soon as the two overlap.
    private func speech(during word: HeardWord) -> Speech? { speeches.last { word.end > $0.start + 0.1 && word.start < $0.last + Self.echo } }

    /// Leaves out what came from the Mac itself. Someone may talk over it: with the name, or to stop it.
    private func withoutEcho(_ words: [HeardWord]) -> [HeardWord] {
        var clean: [HeardWord] = [], over: [HeardWord] = []
        for word in words {
            guard let speech = speech(during: word) else {
                (clean, over) = (clean + [word], over + [word])
                continue
            }
            // Two voices at once come as one sentence: "ISO 800 stop one slash 200". The app never says "stop" by itself, or then it does not count.
            if SpokenGrammar.words(in: word.text).contains(where: { ["stop", "quiet", "silence", "enough"].contains($0.text) && !speech.words.contains($0.text) }) { return [word] }
            if !SpokenGrammar.words(in: word.text).allSatisfy({ speech.words.contains($0.text) }) { over.append(word) }
        }
        guard clean.count < over.count else { return clean }
        let text = SpokenGrammar.words(in: Self.text(over))
        if SpokenCommand.calls(in: text, name) != nil { return over }
        let order = SpokenGrammar(text, isAddressed: false).parse()
        return order.isWhole && order.commands.allSatisfy(\.isStop) ? over : clean
    }

    private static func text(_ words: some Sequence<HeardWord>) -> String { words.map(\.text).joined(separator: " ") }

    // MARK: What was said

    /// - Parameters:
    ///   - words: The whole sentence so far. It may be corrected later.
    ///   - isFinal: Whether the Mac says that the sentence is over and will not change any more.
    public mutating func hear(_ words: [HeardWord], isFinal: Bool) -> Result {
        // Every second of sound is understood once, whatever arrives again.
        heard = words.filter { ($0.start + $0.end) / 2 > finished }
        return understand(isFinal ? .final : .growing)
    }

    /// Nobody has said anything for a while, and the Mac did not notice that the sentence is over.
    public mutating func pauses() -> Result { understand(.paused) }

    /// It is quiet for a moment, and the text goes up to there. Whatever is complete need not wait for the end of the sentence,
    /// and someone who only took a breath goes on: the text keeps growing, and each order is handed out once.
    public mutating func breathes() -> Result { understand(.quiet) }

    /// When the last word ended that arrived, in seconds of sound.
    public var end: Double? { heard.last?.end }

    private enum Moment { case growing, quiet, paused, final }

    private mutating func understand(_ moment: Moment) -> Result {
        let mine = withoutEcho(heard), end = mine.last?.end ?? heard.last?.end ?? finished
        defer {
            if moment == .final {
                finished = max(finished, heard.last?.end ?? finished)
                (heard, done) = ([], [])
            }
        }
        var result = Result()
        guard let first = mine.first else { return result }
        var words = SpokenGrammar.words(in: Self.text(mine)), orders: [SpokenOrder] = []
        let calls = SpokenCommand.calls(in: words, name)
        if let calls {
            (result.isNamed, result.isMeant) = (true, true)
            orders = calls.map { SpokenGrammar($0, isAddressed: true).parse() }
            result.shown = calls.filter { !$0.isEmpty }.map(Self.text).joined(separator: ", ")
            // "Take a photo, camera."
            if needsName, calls.count == 1, calls[0].isEmpty, moment != .growing {
                let before = SpokenGrammar(Array(words.dropLast(SpokenGrammar.words(in: name).count)), isAddressed: false).parse()
                if before.isWhole { orders = [before] }
            }
        } else if let open, first.end - open.end < 4 {
            words = open.words + words
            result.isMeant = true
            orders = [SpokenGrammar(words, isAddressed: true).parse()]
            result.shown = Self.text(words)
        } else {
            // The Mac may end the sentence after the name, or in the middle: "Camera." "It's too dark."
            let order = SpokenGrammar(words, isAddressed: first.end < continuesUntil).parse(), isStop = order.isWhole && order.commands.allSatisfy(\.isStop)
            // The end of a word is certain. Its beginning may lie right behind the last sentence, however long ago that was.
            let goesOn = first.end <= awakeUntil + 0.6, isRecent = first.end <= named + Self.longest
            // What sounds like the last answer is its echo, late or misjudged.
            let isEcho = speeches.last.map { speech in first.end < speech.last + 5 && words.allSatisfy { speech.words.contains($0.text) } } ?? false
            if order.isWhole, !isEcho || isStop, !needsName || goesOn || isStop && (isBusy || isRecent || speeches.last.map { first.end < $0.last + 2 } == true) || order.commands == [.stopListening] {
                result.isMeant = true
                orders = [order]
                result.shown = Self.text(words)
            } else {
                result.lacksName = needsName && order.isWhole && !isEcho && moment == .final
            }
        }
        guard result.isMeant else { return result }
        if result.isNamed {
            (named, awakeUntil) = (end, max(awakeUntil, end + Self.pause + 1))
            continuesUntil = end + (orders.last?.commands.isEmpty == false ? 2 : Self.pause + 1)
        }

        let commands = orders.dropLast().flatMap(\.commands) + (orders.last.map { $0.isWorthDoing ? $0.commands : [] } ?? [])
        // Nothing that was said before "stop" is wanted any more.
        if let stop = commands.last(where: \.isStop), moment != .growing || commands.count == 1 && (isBusy || stop != .halt) {
            result.commands = done.contains(stop) ? [] : [stop]
            done.append(stop)
            if stop == .halt { (awakeUntil, continuesUntil, open) = (end - 1, end, nil) }
            return result
        }
        let open = new(in: commands), isUnclear = orders.last.map { !$0.unclear.isEmpty || !$0.commands.isEmpty && !$0.isWorthDoing } ?? false
        // Unclear words may still be corrected, and a name may still grow: "Li" became "lipstick". A value can be corrected
        // later, but a set is made once.
        if moment == .growing || moment != .final && isUnclear || moment == .quiet && open.contains(where: \.hasName) {
            result.isWaiting = isUnclear || !open.isEmpty
            return result
        }
        result.commands = open
        done += result.commands
        if moment == .final {
            self.open = orders.last.flatMap { $0.open.isEmpty ? nil : ($0.open, end) }
            if let last = orders.last { result.unclear = last.commands.isEmpty || last.isWorthDoing ? last.unclear : [Self.text(calls?.last ?? words)] }
        }
        if !commands.isEmpty { awakeUntil = max(awakeUntil, min(end + Self.pause, named + Self.longest)) }
        return result
    }

    private static func text(_ words: [SpokenGrammar.Word]) -> String { words.map(\.text).joined(separator: " ") }

    /// Without what was already carried out of this sentence. A value that was corrected since then counts.
    private func new(in commands: [SpokenCommand]) -> [SpokenCommand] {
        var done = done
        return commands.compactMap { command in
            guard let place = done.firstIndex(where: { $0.isSame(as: command) }) else { return command }
            let before = done.remove(at: place)
            switch (before, command) {
            case (.change, .change): return before == command ? nil : command
            case (.stops(let setting, let old), .stops(_, let new)): return abs(new - old) < 0.01 ? nil : .stops(setting, new - old)
            default: return nil
            }
        }
    }
}

extension SpokenCommand {
    fileprivate var hasName: Bool { if case .nextSet(let name) = self { !(name ?? "").isEmpty } else { false } }

    /// Whether it is about the same thing, so that one can be a correction of the other.
    fileprivate func isSame(as other: SpokenCommand) -> Bool {
        switch (self, other) {
        case (.change(let one, _), .change(let two, _)): one == two
        case (.stops(let one, _), .stops(let two, _)): one == two
        case (.nextSet, .nextSet), (.warmth, .warmth): true
        default: self == other
        }
    }
}

extension HeardWord {
    /// Puts the words together from the pieces that the Mac hands out. A piece may be a part of a word, one word, or several.
    public static func words(in pieces: [(text: String, start: Double, end: Double)]) -> [HeardWord] {
        var words: [HeardWord] = [], isOpen = false
        for piece in pieces {
            let count = Double(max(piece.text.count, 1)), length = max(piece.end - piece.start, 0)
            for (place, letter) in piece.text.enumerated() {
                guard !letter.isWhitespace else {
                    isOpen = false
                    continue
                }
                let start = piece.start + length * Double(place) / count, end = piece.start + length * Double(place + 1) / count
                if isOpen, let last = words.indices.last {
                    words[last].text.append(letter)
                    words[last].end = max(words[last].end, end)
                } else {
                    words.append(HeardWord(String(letter), start, end))
                    isOpen = true
                }
            }
        }
        return words
    }
}
