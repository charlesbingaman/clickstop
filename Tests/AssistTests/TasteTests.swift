import Foundation
import Testing
@testable import Assist

@Suite struct TasteTests {
    /// The same numbers every time.
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// Bursts judged by someone who picks with `wants`, and is not always sure.
    private func book(_ groups: Int, seed: UInt64 = 1, doubt: Double = 0.3, wants: (Traits) -> Double) -> TasteBook {
        var dice = Dice(state: seed), book = TasteBook()
        for group in 0..<groups {
            let set = Double.random(in: 0.2...0.7, using: &dice)
            let photos = (0..<Int.random(in: 3...7, using: &dice)).map { _ in
                Traits([.sharpness: Double.random(in: 1...3, using: &dice), .eyes: Double.random(in: 0.2...0.35, using: &dice),
                        .brightness: set + Double.random(in: -0.08...0.08, using: &dice), .smile: Double.random(in: 0.3...0.6, using: &dice)])
            }
            let scores = photos.map { wants($0) + Double.random(in: -doubt...doubt, using: &dice) }
            let favorite = scores.firstIndex(of: scores.max()!)!
            book.note(TasteLesson(photos: photos, liking: photos.indices.map { $0 == favorite ? 1 : 0 }), of: "\(group)")
        }
        return book
    }

    @Test func learnsSomeoneWhoLikesDarkAndSoft() {
        let taste = Taste(learningFrom: book(80) { -20 * $0[.brightness]! - 1.0 * $0[.sharpness]! })
        #expect(taste.isBetter && taste.hits! > 0.7 && taste.hits! > taste.usualHits! + 0.3, "\(taste)")
        #expect(Set(taste.habits.prefix(2)) == ["darker frames", "softer frames"], "\(taste.habits)")
        let photos = [Traits([.brightness: 0.6, .sharpness: 2]), Traits([.brightness: 0.5, .sharpness: 2])]
        #expect(taste.best(of: photos) == 1)
        #expect(taste.reasons(for: 1, of: photos) == ["darker"])
    }

    @Test func saysHonestlyWhenThereIsNothingToLearn() {
        let taste = Taste(learningFrom: book(60, doubt: 5) { _ in 0 })
        #expect(abs(taste.hits! - taste.guessHits!) < 0.2, "\(taste)")
        let few = Taste(learningFrom: book(6) { -$0[.brightness]! })
        #expect(!few.isBetter && few.hits == nil && few.habits.isEmpty)
    }

    @Test func startsWithWhatMostWant() {
        let photos = [Traits([.sharpness: 2, .eyes: 0.1]), Traits([.sharpness: 2, .eyes: 0.32]), Traits([.sharpness: 1, .eyes: 0.32])]
        #expect(Taste.usual.best(of: photos) == 1)
        #expect(Taste.usual.best(of: [Traits(), Traits()]) == nil)
        #expect(Taste.usual.reasons(for: 0, of: [Traits()]).isEmpty)
    }

    @Test func judgingAgainReplacesTheLesson() {
        var book = TasteBook()
        let photos = [Traits([.smile: 0.4]), Traits([.smile: 0.5])]
        // Nothing liked more than the rest, a pick, the same again, a change of mind, and the mark taken away.
        let news = [[0, 0], [1, 0], [1, 0], [0, 1], [0, 0]].map { liking in
            let isNew = book.note(TasteLesson(photos: photos, liking: liking), of: "a")
            return "\(isNew) \(book.lessons.count)"
        }
        #expect(news == ["false 0", "true 1", "false 1", "true 1", "true 0"])
    }

    @Test func isKeptAsAFile() throws {
        let book = book(30) { $0[.smile]! }
        let read = try JSONDecoder().decode(TasteBook.self, from: JSONEncoder().encode(book))
        #expect(read == book && Taste(learningFrom: read) == Taste(learningFrom: book))
    }
}
