import Assist
import Foundation
import Testing
@testable import Clickstop

/// Asks the language model of this Mac, which GitHub's Macs do not have: `TRY_MODEL=1 swift test --filter SpeechMind`.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["TRY_MODEL"] != nil)) struct SpeechMindTests {
    /// What is said, and everything that would be a good answer. None means that it was only talk.
    private static let sentences: [(String, [[SpokenCommand]])] = [
        ("get a little more light in here", [[.stops(nil, 1.0 / 3)]]), ("I need some more light on this", [[.stops(nil, 1.0 / 3)]]), ("the picture is way too dark for me", [[.stops(nil, 1.0 / 3)], [.stops(nil, 2.0 / 3)]]),
        ("can we go two stops darker on this one", [[.stops(nil, -2)]]), ("give it another third of a stop of light", [[.stops(nil, 1.0 / 3)]]),
        ("blur the background a bit more", [[.stops(.aperture, 1)]]), ("I want everything from front to back in focus", [[.stops(.aperture, -1)]]), ("freeze the splash", [[.stops(.shutterSpeed, -1)]]), ("I want to see the water blur", [[.stops(.shutterSpeed, 1)]]),
        ("that's too noisy, bring the sensitivity down", [[.stops(.iso, -1)]]), ("it looks a bit cold", [[.warmth(400)], [.warmth(200)]]), ("the skin looks too orange", [[.warmth(-400)], [.warmth(-200)]]),
        ("grab a frame", [[.shoot]]), ("alright let's grab three quick ones", [[.shoot, .shoot, .shoot]]), ("get me another picture of that", [[.shoot]]), ("a bit more light and then grab one", [[.stops(nil, 1.0 / 3), .shoot]]),
        ("let's go with f four on the lens and grab a shot", [[.change(.aperture, "4"), .shoot]]), ("put the lens at five six and the ISO at two hundred, then shoot", [[.change(.aperture, "5.6"), .change(.iso, "200"), .shoot]]),
        ("I need a two fiftieth and ISO 100 for the flash", [[.change(.shutterSpeed, "1/250"), .change(.iso, "100")]]), ("use tungsten light settings", [[.change(.whiteBalance, "Tungsten")]]), ("we're in the shade now, adjust the white balance", [[.change(.whiteBalance, "Shade")]]),
        ("let me control everything myself", [[.change(.mode, "M")]]), ("I'll set the aperture and you do the rest", [[.change(.mode, "Av")]]),
        ("put these two next to each other", [[.act(.compare)]]), ("let me have a closer look at that", [[.act(.zoom)]]), ("compare these and then look closer", [[.act(.compare), .act(.zoom)]]), ("bring back the whole picture", [[.leave(.zoom)]]),
        ("that one is a winner", [[.act(.flag(.pick))]]), ("that one's no good, throw it out", [[.act(.flag(.reject))]]), ("give this one the full five stars", [[.act(.stars(5))]]), ("make that one blue", [[.act(.color(.blue))]]),
        ("show me the one I just took", [[.latest]]), ("jump to the following picture", [[.act(.next)]]), ("let's see the live picture again", [[.showLiveView]]), ("is there a hair on the plate", [[.findFlaws]]),
        ("on to the next dish", [[.nextSet(nil)]]), ("new setup called red velvet", [[.nextSet("Red velvet")]]), ("this is how the set should look from now on", [[.makeReference]]), ("oh put that back the way it was", [[.undo]]),
        ("start filming this", [[.record(true)]]), ("what a lovely afternoon", [[]]), ("is really heavy today", [[]]), ("can someone get me a coffee", [[]]), ("needs a new battery soon", [[]]), ("bag is in the other room", [[]]),
        ("and the tripod go in the van", [[]]), ("was my grandfather's", [[]]), ("what time is lunch", [[]]), ("could you move a little to the left", [[]]), ("smile for me", [[]]), ("I like how the sauce runs down there", [[]]),
    ]

    @Test func understandsOtherWords() async {
        let mind = SpeechMind()
        guard mind.isReady else { return print("This Mac has no language model") }
        mind.warmUp()
        try? await Task.sleep(for: .seconds(2))
        var right = 0, silent = 0, wrong: [String] = [], times: [Double] = []
        for (text, answers) in Self.sentences {
            // As in the app, only what the rules do not know is asked.
            let rules = SpokenCommand.order(text), began = ContinuousClock.now
            let found = rules.isWhole ? rules.commands : await mind.read(text)
            let time = Double((ContinuousClock.now - began).components.attoseconds) / 1e18 + Double((ContinuousClock.now - began).components.seconds)
            if !rules.isWhole { times.append(time) }
            let isRight = answers.contains { $0 == found ?? [] }
            if isRight { right += 1 } else if found?.isEmpty != false { silent += 1 } else { wrong.append(text) }
            print("\(isRight ? "right" : found?.isEmpty != false ? "SILENT" : "WRONG ") \(rules.isWhole ? "rules" : String(format: "%.2f s", time))  \(text)  =>  \(found.map { $0.map(\.words).joined(separator: ", ") } ?? "no answer")")
        }
        times.sort()
        print("Right: \(right) of \(Self.sentences.count), silent: \(silent), wrong: \(wrong.count), middle time \(times[times.count / 2]) s, longest \(times.last ?? 0) s")
        #expect(wrong.count <= 5, "\(wrong)")
    }
}
