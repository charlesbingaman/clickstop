import Foundation
import Shortcuts
import Words

/// One page of the manual.
public struct Article: Identifiable, Hashable, Sendable {
    /// Stands in links and in what someone read last, so it must not change.
    public let id: String
    public let title: String
    public let symbol: String
    /// What the page is about, in one sentence below the title.
    public let summary: String
    public let blocks: [Block]
    /// The step of the tour that shows it in the app itself.
    public let step: String?
    /// Other names for the same thing, for the search.
    let words: String

    /// - Parameters:
    ///   - text: see `Block.read`.
    init(_ id: String, _ title: String, _ symbol: String, _ summary: String, step: String? = nil, words: String = "", _ text: String) {
        (self.id, self.title, self.symbol, self.summary, self.step, self.words) = (id, curled(loc(help: title)), symbol, curled(loc(help: summary)), step, words)
        blocks = Block.read(text)
    }

    /// Every command that the page explains.
    public var commands: [KeyCommand] { blocks.flatMap(\.commands) }
    var links: [String] { blocks.flatMap(\.lines).flatMap(\.links) }
}

/// The manual, in the order in which one would read it.
public enum Handbook {
    public struct Part: Identifiable, Hashable, Sendable {
        public let title: String
        public let articles: [Article]
        public var id: String { title }
    }

    public static let parts: [Part] = [
        Part(title: loc(help: "First Steps"), articles: firstSteps),
        Part(title: loc(help: "Your Kind of Work"), articles: MainUse.allCases.map(\.article)),
        Part(title: loc(help: "Shooting"), articles: shooting),
        Part(title: loc(help: "Checking the Picture"), articles: checking),
        Part(title: loc(help: "On Set"), articles: onSet),
        Part(title: loc(help: "Choosing Photos"), articles: choosing),
        Part(title: loc(help: "Library and Files"), articles: files),
        Part(title: loc(help: "Handing Photos On"), articles: handingOn),
        Part(title: loc(help: "Making It Yours"), articles: settings),
        Part(title: loc(help: "If Something Is Wrong"), articles: trouble),
    ]

    public static let articles = parts.flatMap(\.articles)
    private static let byID = Dictionary(articles.map { ($0.id, $0) }) { first, _ in first }

    public static func article(_ id: String) -> Article? { byID[id] }

    /// The page that says the most about a command.
    public static func article(about command: KeyCommand) -> Article? {
        // A page that lists it beside many others says little about it.
        func share(_ article: Article) -> Double {
            let own = article.commands.count { $0 == command }
            return Double(own) / Double(article.commands.count)
        }
        return articles.filter { $0.commands.contains(command) }.max { share($0) < share($1) }
    }

    // MARK: Searching

    /// What the search looks through, made once for a set of keys because it is asked for with each letter.
    public struct Index: Sendable {
        private let pages: [(article: Article, title: String, words: String, headings: String, text: String)]
        private let answers: Later<Answers>
        /// With the keys that the app comes with, once for everyone.
        private static let usual = Later { Answers(KeyMap()) }

        public init(_ keys: KeyMap = KeyMap()) {
            answers = keys == KeyMap() ? Self.usual : Later { Answers(keys) }
            pages = Handbook.articles.map { article in
                let headings = article.blocks.compactMap { if case .heading(let title) = $0 { title } else { nil } }.joined(separator: " ")
                let commands = article.commands.map(\.title).joined(separator: " ")
                return (article, Self.fold(article.title), Self.fold(article.words + " " + article.summary), Self.fold(headings + " " + commands),
                        Self.fold(article.blocks.map { $0.plain(keys) }.joined(separator: " ")))
            }
        }

        private static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

        /// A page, and the passage on it if that is known.
        public struct Hit: Hashable, Identifiable, Sendable {
            public let article: Article
            public let answer: Answer?
            public var id: String { answer?.id ?? article.id }

            /// In one line: "Adjust: Crop".
            public var title: String { answer.map { $0.title == article.title ? article.title : "\(article.title): \($0.title)" } ?? article.title }

            public init(_ answer: Answer) { (article, self.answer) = (answer.article, answer) }
            public init(_ article: Article) { (self.article, answer) = (article, nil) }
        }

        /// The best first. Words are looked up as they are, and a question is answered. Empty if the manual has nothing about it.
        public func search(_ text: String, atMost most: Int = 6) -> [Hit] {
            func pages() -> [Hit] { find(text).map { Hit($0) } }
            func passages() -> [Hit] { answers(to: text, atMost: most).map { Hit($0) } }
            let isQuestion = Self.isQuestion(text) || text.split(separator: " ").count > 4, first = isQuestion ? passages() : pages()
            return first.isEmpty ? isQuestion ? pages() : passages() : first
        }

        /// The passages that answer a question in anyone's own words, one of each page.
        /// - Parameter isSure: only those that fit well, for words that are no question.
        public func answers(to question: String, atMost most: Int = 3, isSure: Bool = false) -> [Answer] { answers.value.find(question, atMost: most, isSure: isSure) }

        /// Whether it asks for something, and does not name it.
        public static func isQuestion(_ text: String) -> Bool {
            let words = Answers.fold(text).split(separator: " ").map(String.init)
            guard let first = words.first else { return false }
            return words.count > 1 && (asking.contains(first) || text.trimmingCharacters(in: .whitespaces).hasSuffix("?") || text.hasSuffix("\u{FF1F}"))
        }

        private static let asking: Set<String> = ["how", "hows", "why", "what", "whats", "where", "wheres", "when", "which", "who", "whose", "help", "can", "cant", "could", "does", "doesnt", "is", "isnt", "are", "am", "will", "wont", "should", "did"]

        /// The best first. Every word has to be on the page, and the last one may not be finished yet.
        public func find(_ text: String) -> [Article] {
            let words = Self.fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !Self.empty.contains($0) }
            guard !words.isEmpty else { return [] }
            let found = pages.enumerated().compactMap { place, page -> (article: Article, worth: Int, place: Int)? in
                var worth = 0
                for word in words {
                    let title = Self.begins(word, in: page.title), also = Self.begins(word, in: page.words), heading = Self.begins(word, in: page.headings)
                    guard title || also || heading || Self.begins(word, in: page.text) else { return nil }
                    worth += title ? 8 : also ? 4 : heading ? 2 : 1
                }
                return (page.article, worth, place)
            }
            return found.sorted { ($0.worth, -$0.place) > ($1.worth, -$1.place) }.map(\.article)
        }

        /// Words that a question has and a page need not have.
        private static let empty: Set<String> = ["a", "an", "the", "how", "do", "does", "i", "to", "of", "in", "on", "is", "it", "my", "can", "what", "why", "where", "for", "with", "and", "or", "over"]

        /// Whether a word begins like this. "expo" finds "exposure", but "tar" does not find "start".
        private static func begins(_ start: String, in text: String) -> Bool {
            var rest = Substring(text)
            while let found = rest.range(of: start) {
                if found.lowerBound == text.startIndex { return true }
                let before = text[text.index(before: found.lowerBound)]
                // Japanese writes its words without spaces.
                if !before.isLetter && !before.isNumber || before.unicodeScalars.first.map({ $0.value >= 0x3040 }) == true { return true }
                rest = rest[found.upperBound...]
            }
            return false
        }
    }

    /// Made when it is first asked for, because most of the time nobody asks.
    private final class Later<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock(), make: @Sendable () -> Value
        private var made: Value?

        init(_ make: @escaping @Sendable () -> Value) { self.make = make }

        var value: Value {
            lock.withLock {
                if let made { return made }
                let new = make()
                made = new
                return new
            }
        }
    }

    // MARK: For the web

    /// The whole manual as one file, which a test compares, so that it cannot fall behind.
    public static func markdown(_ keys: KeyMap = KeyMap()) -> String {
        func anchor(_ id: String) -> String { "#" + id }
        var text = "# Clickstop manual\n\nThe same pages are in the app, under Help > Clickstop Help. There they show the keys that you have chosen; here they show the ones the app comes with.\n"
        for part in parts {
            text += "\n- **\(part.title)**: " + part.articles.map { "[\($0.title)](\(anchor($0.id)))" }.joined(separator: ", ")
        }
        for part in parts {
            text += "\n\n## \(part.title)"
            for article in part.articles {
                text += "\n\n<a id=\"\(article.id)\"></a>\n### \(article.title)\n\n\(article.summary)"
                var last: Block?
                for block in article.blocks {
                    text += (last.map(block.follows) == true ? "\n" : "\n\n") + block.markdown(keys, link: anchor)
                    last = block
                }
            }
        }
        return text + "\n"
    }
}
