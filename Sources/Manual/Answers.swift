import Foundation
import Shortcuts
import Words

/// A passage of the manual that answers a question. It is shown as it is written, so nothing is said that the manual does not say.
public struct Answer: Identifiable, Hashable, Sendable {
    public let article: Article
    /// Where in the page it begins and ends.
    public let block: Int, lastBlock: Int
    /// What it is about: the words before it, or what stands above it.
    public let title: String
    /// The passage itself, with the keys that are set now.
    public let text: String
    /// If it is about one command, whose key stands before it.
    let command: KeyCommand?
    /// The page, and the place on it: "series#5", or "series#5-7" if it is a list.
    public var id: String { block < 0 ? article.id : lastBlock > block ? "\(article.id)#\(block)-\(lastBlock)" : "\(article.id)#\(block)" }
}

/// Finds the passage for a question in everyone's own words, by fixed rules and without a language model.
///
/// Not every word has to be there. Rare words count more than common ones, a word counts more in the passage than elsewhere on its page,
/// and words that mean the same are taken for each other. If too little of the question is found, there is no answer.
struct Answers: Sendable {
    private struct Passage: Sendable {
        let answer: Answer
        let own: Set<String>, title: Set<String>, heading: Set<String>
        let page: Int
        let length: Int
        /// The words of each question that it is known to answer.
        var asked: [Set<String>] = []
        /// All words of these questions.
        var known: Set<String> = []
        /// All of them, because most words are in none.
        var all: Set<String> = []
    }
    private struct Page: Sendable { let title: Set<String>, words: Set<String>, all: Set<String> }

    private let passages: [Passage]
    private let pages: [Page]
    /// On how many pages each word stands.
    private let counts: [String: Int]

    init(_ keys: KeyMap) {
        var passages: [Passage] = [], pages: [Page] = []
        for (number, article) in Handbook.articles.enumerated() {
            for piece in Self.pieces(of: article, keys) {
                let words = piece.text(keys, hasSigns: false)
                passages.append(Passage(answer: Answer(article: article, block: piece.block, lastBlock: max(piece.last, piece.block), title: piece.title ?? piece.heading ?? article.title, text: piece.text(keys, hasSigns: true), command: piece.command),
                                        own: Set(Self.stems(words)), title: Set(Self.stems(piece.title ?? "")), heading: Set(Self.stems(piece.heading ?? "")), page: number, length: words.count))
            }
            let title = Set(Self.stems(article.title)), words = Set(Self.stems(article.words + " " + article.summary))
            let text = article.blocks.map { $0.plain(keys) }.joined(separator: " ")
            pages.append(Page(title: title, words: words, all: title.union(words).union(Self.stems(text))))
        }
        var known = pages.map(\.all)
        for (place, question) in Self.known(passages.map(\.answer)) {
            let words = Set(Self.words(of: question).filter { !Self.empty.contains($0) }.map(Self.stem))
            passages[place].asked.append(words)
            passages[place].known.formUnion(words)
            known[passages[place].page].formUnion(words)
        }
        for place in passages.indices { passages[place].all = passages[place].own.union(passages[place].title).union(passages[place].heading).union(passages[place].known) }
        (self.passages, self.pages) = (passages, pages)
        counts = known.reduce(into: [:]) { counts, words in for word in words { counts[word, default: 0] += 1 } }
    }

    /// Each question that is written down, and the passage for it.
    static func known(_ all: [Answer]) -> [(place: Int, question: String)] {
        Questions.all.split(separator: "\n").flatMap { line -> [(place: Int, question: String)] in
            guard let end = line.range(of: ": "), let place = Self.place(of: String(line[..<end.lowerBound]), all) else { return [] }
            return line[end.upperBound...].split(separator: ";").map { (place, String($0)) }
        }
    }

    /// "series/Bulb" is a passage with this title, "series/Movies#2" the second one with it, and "series" the first of the page.
    static func place(of name: String, _ all: [Answer]) -> Int? {
        let halves = name.split(separator: "/", maxSplits: 1).map(String.init)
        guard halves.count > 1 else { return all.firstIndex { $0.article.id == name && $0.block >= 0 } }
        let ends = halves[1].split(separator: "#").map(String.init), number = ends.count > 1 ? Int(ends[1]) ?? 1 : 1
        // The questions name each passage by its English title.
        let title = curled(loc(help: ends[0].replacing("\u{2019}", with: "'").replacing("\u{201C}", with: "\"").replacing("\u{201D}", with: "\"")))
        let fitting = all.indices.filter { all[$0].article.id == halves[0] && all[$0].block >= 0 && (all[$0].title == title || all[$0].command?.rawValue == ends[0]) }
        return fitting.indices.contains(number - 1) ? fitting[number - 1] : nil
    }

    private struct Piece {
        let block: Int
        var title: String?
        let heading: String?
        var command: KeyCommand?
        var lines: [(number: Int?, line: Line)]
        var last = -1

        func text(_ keys: KeyMap, hasSigns: Bool) -> String {
            lines.map { ($0.number.map { "\($0). " } ?? "") + $0.line.plain(keys, hasSigns: hasSigns) }.joined(separator: " ")
        }
    }

    /// What can stand alone as an answer: a paragraph, a row, or all of a list.
    private static func pieces(of article: Article, _ keys: KeyMap) -> [Piece] {
        var pieces = [Piece(block: -1, heading: nil, lines: [(nil, Line(article.summary))])], heading: String?, last: Block?
        for (place, block) in article.blocks.enumerated() {
            func goOn(_ number: Int?, _ line: Line) {
                // What a list of bullets is about stands right before it.
                let isLed = if case .text? = last, number == nil { true } else { false }
                if isLed || last.map(block.follows) == true {
                    pieces[pieces.count - 1].lines.append((number, line))
                    pieces[pieces.count - 1].last = place
                } else { pieces.append(Piece(block: place, heading: heading, lines: [(number, line)])) }
            }
            switch block {
            case .heading(let title): heading = title
            case .keys, .script: break
            case .row(_, let title, let line):
                // "J" says nothing without the page around it, and the name of the command does.
                let command: KeyCommand? = if title.parts.count == 1, case .key(let command, _)? = title.parts.first { command } else { nil }
                pieces.append(Piece(block: place, title: command?.title ?? title.plain(keys), heading: heading, command: command, lines: [(nil, line)]))
            case .text(let line), .tip(let line): pieces.append(Piece(block: place, heading: heading, lines: [(nil, line)]))
            case .step(let number, let line): goOn(number, line)
            case .bullet(let line): goOn(nil, line)
            }
            last = block
        }
        return pieces
    }

    var every: [Answer] { passages.map(\.answer) }

    // MARK: Asking

    /// The best first, one for each page. Empty if the manual does not say it.
    func find(_ question: String, atMost most: Int = 3, isSure: Bool = false) -> [Answer] {
        let all = rank(question)
        // What fits much worse than the first only distracts from it.
        let least = max((all.first?.worth ?? 0) * 0.55, isSure ? 1.8 : 0)
        return all.prefix(most).filter { $0.worth >= least }.map(\.answer)
    }

    /// How much of the question has to be found.
    static let least = 0.6
    /// How close it has to come to a question that is written down.
    static let alike = 0.6

    /// Pages that touch on everything, and leave the answer to another one.
    private static let general = Set(MainUse.allCases.map(\.article.id) + ["first-shoot", "screen", "command-box", "voice", "automation"])

    /// Whoever writes one of these has a problem.
    private static let troubles: Set<String> = ["not", "no", "why", "wont", "doesnt", "dont", "didnt", "isnt", "arent", "cant", "cannot", "never", "nothing", "stopped", "stops", "keeps", "missing", "lost", "losing", "slow", "slowly", "error", "problem", "wrong", "fails", "failed", "busy", "stuck", "broken", "black", "dead"]

    func rank(_ question: String) -> [(answer: Answer, worth: Double)] {
        let terms = terms(of: question)
        guard !terms.isEmpty else { return [] }
        // What is wrong stands on other pages than how it is done.
        let isTrouble = !Self.troubles.isDisjoint(with: Self.split(Self.fold(question)))
        let asked = Set(terms.flatMap(\.words.keys))
        func share(_ words: Set<String>) -> Double { words.isEmpty ? 0 : Double(words.intersection(asked).count) / Double(words.count) }
        let whole = terms.reduce(0) { $0 + $1.weight }
        // The other way round, since it is asked with each letter: for a word, the terms that it stands for.
        var meant: [String: [(term: Int, likeness: Double)]] = [:]
        for (number, term) in terms.enumerated() { for (word, likeness) in term.words { meant[word, default: []].append((number, likeness)) } }
        let onPages = pages.map { page in
            terms.map { term in
                term.words.reduce(0.0) { best, word in
                    guard page.all.contains(word.key) else { return best }
                    return max(best, (page.title.contains(word.key) ? 0.85 : page.words.contains(word.key) ? 0.75 : 0.4) * word.value)
                }
            }
        }
        var best: [Int: (passage: Passage, worth: Double)] = [:]
        for passage in passages {
            let page = pages[passage.page]
            let under = passage.heading.count > 1 && share(passage.heading) == 1 ? 1 : 0.75
            var found = 0.0, near = 0.0
            for (number, term) in terms.enumerated() {
                var close = 0.0
                for (word, likeness) in term.words where passage.all.contains(word) {
                    let part = passage.title.contains(word) ? 1 : passage.own.contains(word) ? 0.9 : passage.heading.contains(word) ? under : 0.7
                    close = max(close, part * likeness)
                }
                found += max(onPages[passage.page][number], close) * term.weight
                near += close * term.weight
            }
            // The question that comes closest among those written down for it.
            let same = passage.asked.reduce(0.0) { best, known in
                var hits: [Int: (word: String, likeness: Double)] = [:]
                for word in known {
                    for (term, likeness) in meant[word] ?? [] where hits[term].map({ (likeness, $0.word) > ($0.likeness, word) }) ?? true { hits[term] = (word, likeness) }
                }
                guard !hits.isEmpty else { return best }
                let hit = hits.reduce(0) { $0 + $1.value.likeness * terms[$1.key].weight }, used = Set(hits.values.map(\.word))
                return max(best, 2 * hit / (whole + known.reduce(0) { $0 + (used.contains($1) ? 0 : weight(of: $1)) } + hit))
            }
            guard found / whole >= Self.least || same >= Self.alike else { continue }
            // A page or a passage that is about just this comes before one that mentions it. One word above a row can mean anything.
            let single = passage.title.count == 1 ? 0.5 : 1
            let about = 0.35 * share(page.title) + 0.3 * max(share(passage.title) * single, share(passage.heading)) - (Self.general.contains(passage.answer.article.id) ? 0.15 : 0)
                + (passage.answer.article.id.hasPrefix("trouble") ? isTrouble ? 0.12 : -0.15 : 0)
            // A long passage has many words by chance, and the sentence below the title says little.
            let worth = found / whole + 0.45 * near / whole + about + 1.5 * same - 0.04 * Double(passage.length) / 500 - (passage.answer.block < 0 ? 0.05 : 0)
            if worth > best[passage.page]?.worth ?? 0 { best[passage.page] = (passage, worth) }
        }
        return best.sorted { ($0.value.worth, -$0.key) > ($1.value.worth, -$1.key) }.map { ($0.value.passage.answer, $0.value.worth) }
    }

    /// One word of the question, with everything that means the same.
    private struct Term { let words: [String: Double], weight: Double }

    /// What a word says about a question. What is on every page says little.
    private func weight(of word: String) -> Double { 0.15 + log((Double(pages.count) + 1) / max(Double(counts[word] ?? 0), 0.5)) }

    private static func words(of question: String) -> [String] {
        var text = " " + fold(question) + " "
        for (said, meant) in sayings { text = text.replacingOccurrences(of: " \(said) ", with: " \(meant) ") }
        return split(text)
    }

    private func terms(of question: String) -> [Term] {
        let said = Self.words(of: question)
        var words: [String] = [], place = 0
        while place < said.count {
            // "Time lapse" is "timelapse", if the manual writes it so.
            if place + 1 < said.count, !Self.empty.contains(said[place]), !Self.empty.contains(said[place + 1]), counts[Self.stem(said[place] + said[place + 1])] != nil {
                words.append(Self.stem(said[place] + said[place + 1]))
                place += 2
            } else {
                if !Self.empty.contains(said[place]), !Self.empty.contains(Self.stem(said[place])) { words.append(Self.stem(said[place])) }
                place += 1
            }
        }
        var seen: Set<String> = []
        return words.filter { seen.insert($0).inserted }.map { word in
            var all = [word: 1.0]
            for group in Self.groups where group.contains(word) { for other in group where other != word { all[other] = 0.85 } }
            if !all.keys.contains(where: { counts[$0] != nil }) { for near in unfinished(word) ?? misspelled(word) { all[near] = 0.8 } }
            // What the manual never mentions is what the question is about, so nothing makes up for it.
            return Term(words: all, weight: all.keys.map(weight).min() ?? 0)
        }
    }

    /// The search goes along with each letter, so the last word can still be missing its end.
    private func unfinished(_ word: String) -> [String]? {
        guard word.count > 2 else { return nil }
        let all = counts.keys.filter { $0.hasPrefix(word) }
        return all.isEmpty ? nil : all
    }

    /// Words of the manual with one letter wrong, missing, too many or in the wrong place.
    private func misspelled(_ word: String) -> [String] {
        guard word.count > 4 else { return [] }
        return counts.keys.filter { abs($0.count - word.count) < 2 && Self.isNear(Array($0), Array(word)) }
    }

    private static func isNear(_ one: [Character], _ other: [Character]) -> Bool {
        guard one.first == other.first else { return false }
        let start = zip(one, other).prefix { $0 == $1 }.count
        let one = one.dropFirst(start), other = other.dropFirst(start)
        if one.count == other.count { return one.dropFirst().elementsEqual(other.dropFirst()) || one.count > 1 && one.prefix(2).elementsEqual(other.prefix(2).reversed()) && one.dropFirst(2).elementsEqual(other.dropFirst(2)) }
        return one.count > other.count ? one.dropFirst().elementsEqual(other) : other.dropFirst().elementsEqual(one)
    }

    // MARK: Words

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0 != "\u{2019}" && $0 != "'" }.map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
            .split(separator: " ").joined(separator: " ")
    }

    private static func split(_ folded: String) -> [String] { folded.split(separator: " ").map(String.init) }

    private static func stems(_ text: String) -> [String] { split(fold(text)).filter { !empty.contains($0) }.map(stem) }

    /// What several forms of a word have in common: "copies", "copied" and "copying" are "copy".
    static func stem(_ word: String) -> String {
        if let odd = odd[word] { return odd }
        guard word.count > 3 else { return word }
        var word = word
        func cut(_ end: String, leaving least: Int) -> Bool {
            guard word.hasSuffix(end), word.count - end.count >= least else { return false }
            word.removeLast(end.count)
            return true
        }
        if cut("ies", leaving: 2) || cut("ied", leaving: 2) { return word + "y" }
        if !word.hasSuffix("ss"), !word.hasSuffix("us") { _ = cut("s", leaving: 3) }
        if cut("ing", leaving: 3) || cut("ed", leaving: 3) {
            // "Cropped" is "crop".
            if word.count > 3, let last = word.last, word.dropLast().last == last, !"lsz".contains(last) { word.removeLast() }
        } else if cut("ly", leaving: 4) {}
        _ = cut("e", leaving: 3)
        return word
    }

    private static let odd = ["movie": "movi", "movies": "movi", "series": "series", "always": "always", "took": "tak", "taken": "tak", "takes": "tak", "taking": "tak", "take": "tak", "shot": "photo", "shots": "photo", "lost": "lose", "loses": "lose", "losing": "lose", "lose": "lose", "sent": "send", "chose": "choos", "chosen": "choos", "found": "find", "kept": "keep", "went": "go", "gone": "go", "goes": "go", "written": "writ", "came": "come", "coming": "come", "hidden": "hid", "using": "use", "used": "use", "uses": "use", "use": "use", "settings": "setting", "setting": "setting", "lens": "lens", "lenses": "lens", "drew": "draw", "drawn": "draw", "bigger": "big", "photography": "photo", "photographs": "photo"]

    /// Words that a question has and an answer need not have.
    private static let empty: Set<String> = Set("""
        a an the and or but if so as at by for from in into of off on onto out over to up with without about than then there here this that these those it its \
        i me my mine we our you your he she they them their is are was were be been being am do does did done doing dont doesnt didnt isnt arent wasnt have has had having \
        can cant cannot could couldnt will wont would wouldnt should shouldnt may might must shall how what why when which who whom whose whats hows wheres whos ive im id ill \
        not no yes any some all every each more most much many very too just only also even still again ever never always really actually please help hey hi ok okay clickstop app program \
        want wants wanted need needs like get gets getting got make makes making made let lets put puts go way ways thing things something anything somehow possible able try trying tried \
        use using used tell know see show mean means seem seems keep keeps set work works working happen happens happened suddenly first one ones while during after before now \
        own other another between because of us upon per via kind sort type good easiest easy quickly quick completely together turn turned turns different difference called call say says said look looks time times differently able around
        """.split { $0 == " " || $0 == "\n" }.map(String.init))

    /// How people say something that the manual says with other words.
    private static let sayings: [(String, String)] = [
        ("get rid of", "reject delete"), ("hook up", "connect"), ("plug in", "connect"), ("without a cable", "wireless"), ("without cable", "wireless"), ("no cable", "wireless"), ("memory card", "card"),
        ("show up", "arrive"), ("showing up", "arrive"), ("fall out", "disconnect"), ("falls out", "disconnect"), ("fall off", "disconnect"), ("comes out", "disconnect"), ("side by side", "compare"),
        ("upside down", "rotate"), ("space bar", "space shutter"), ("second monitor", "second display"), ("other monitor", "second display"), ("last years", "earlier"), ("back up", "backup"),
        ("show me only", "filter"), ("only show", "filter"), ("on windows", "microsoft"), ("log in", "login"), ("sign in", "login"), ("not sharp", "soft"), ("out of focus", "soft"), ("cant see", "black"),
        ("wont take", "shutter fail"), ("doesnt take", "shutter fail"), ("cant take", "shutter fail"), ("not taking", "shutter fail"), ("while shooting", ""), ("while i shoot", ""), ("how the app works", "tutorial"), ("how this app works", "tutorial"), ("how does this app work", "tutorial"), ("how does the app work", "tutorial"), ("how it works", "tutorial"), ("how does it work", "tutorial"),
        ("time lapse", "timelapse"), ("capture one", "captureone"), ("my name", "photographer name"),
        ("doesnt work", "broken"), ("does not work", "broken"), ("wont work", "broken"), ("dont work", "broken"), ("do not work", "broken"), ("not working", "broken"), ("isnt working", "broken"),
    ]

    /// Words that mean the same here.
    private static let groups: [Set<String>] = """
        photo picture image pic photograph
        two several multiple both
        shoot capture
        mac computer laptop macbook imac desktop
        phone iphone android smartphone mobile
        tablet ipad
        interface theme appearance window
        retouch retoucher
        full complete
        connect connection attach pair link reconnect tether
        disconnect drop lose interrupt
        delete remove erase reject trash discard bad
        save store keep
        copy duplicate
        setting setup preset
        nikon fuji fujifilm fujifilms panasonic lumix leica hasselblad olympus pentax brand
        folder directory
        fast faster speed slow slowly quick
        import transfer ingest offload download copy
        arrive appear come
        black dark blank
        dim dark
        bright brighter brightness overexpose blown
        blurry soft sharp unsharp focus
        color tone cast
        orange yellow warm warmer temperature
        blue cool cooler temperature
        display monitor screen tv
        client customer guest
        video movie film clip recording
        rate rating mark star flag
        edit adjust change modify correct fix
        name rename call
        shortcut key hotkey keyboard
        button control
        arrange layout position
        side edge
        permission allow access ask
        crop trim cut
        rotate turn upright flip
        compare difference match
        backup second copy
        noise sound
        timer countdown delay
        timelapse interval intervalometer
        long bulb exposure
        burst continuous
        stack blend merge combine
        hdr bracket
        write describe caption
        keyword tag
        find search look
        practice train learn tutorial tour lesson
        tutorial guide tour
        crash bug problem error
        error problem wrong
        secure security encrypt safe private privacy
        internet online cloud web
        share send deliver
        size resolution large big small
        flash strobe light lamp
        dirt dust speck hair
        eye blink face
        product dish set
        next change switch
        begin start new
        yesterday earlier last before
        accident purpose accidentally
        battery power charge
        level battery
        room space fit full
        script applescript automate
        backdrop background
        touch touchscreen finger tap
        mouse trackpad scroll
        guide line grid
        overlay lay layer top
        disappear away gone vanish
        undo revert restore back reset
        original raw
        quit close
        microphone mic hear
        dead empty
        second extra another
        compatible support
        copyright credit author photographer
        """.split(separator: "\n").map { Set($0.split(separator: " ").map { stem(String($0)) }) }
}
