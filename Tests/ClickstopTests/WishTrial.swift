#if compiler(>=6.4)
import Foundation
import FoundationModels
import NaturalLanguage
import Testing

/// Compares ways to find out what a free sentence means: `TRY_WISHES=1 swift test --filter WishTrial`. Not for the main version.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["TRY_WISHES"] != nil)) struct WishTrial {
    /// Each choice in plain words, and other ways to say it for the comparison by meaning.
    static let wishes: [(name: String, says: [String])] = [
        ("brighter picture", ["the picture is too dark", "I need more light in the photo", "I can't see detail in the shadows", "it looks gloomy"]),
        ("darker picture", ["the picture is too bright", "the highlights are blown out", "the whites are burning out"]),
        ("blurrier background", ["blur the background", "only the front should be sharp", "separate the person from the background"]),
        ("more of the scene sharp", ["everything should be in focus", "the back is out of focus"]),
        ("freeze movement", ["freeze the splash", "the drops should be frozen in the air"]),
        ("show movement as blur", ["the water should look silky", "I want to see motion blur"]),
        ("less grain", ["there is too much noise", "the photo is grainy"]),
        ("warmer colors", ["the photo looks cold and blue", "make it feel cozy"]), ("cooler colors", ["the photo looks too orange", "the skin is too yellow"]),
        ("white balance for daylight", ["we are outside in the sun"]), ("white balance for shade", ["we moved into the shade"]), ("white balance for clouds", ["it is overcast now"]), ("white balance for tungsten lamps", ["we turned on the tungsten lamps"]), ("white balance for flash", ["we are using the strobes now"]),
        ("take a photo", ["get this moment", "press the shutter"]), ("focus again", ["it is not sharp, focus once more"]),
        ("photographer controls everything by hand", ["let me control everything myself"]), ("photographer sets the aperture, camera the rest", ["I set the aperture and you do the rest"]), ("photographer sets the shutter speed, camera the rest", ["I set the shutter speed and you do the rest"]), ("camera decides all settings", ["you decide on the settings"]),
        ("compare photos side by side", ["which of these two is better", "put them up together"]), ("zoom into the photo", ["can I see the label up close"]), ("show the whole photo", ["show all of it again"]),
        ("next photo", ["show me the one after that"]), ("previous photo", ["show me the one before that"]), ("newest photo", ["what did we just shoot"]), ("live view", ["I want to see what the camera sees"]),
        ("mark the photo as good", ["that's a good one, save it"]), ("mark the photo as bad", ["her eyes are closed, get rid of this one", "that one's no good"]),
        ("look for dust and hair in the photo", ["did we get any lint on the jacket"]), ("start the next set", ["we're done with this plate, on to dessert"]), ("make this photo the reference", ["everything should match this photo"]),
        ("undo", ["oops, that was wrong"]), ("start recording a movie", ["start rolling"]), ("stop recording", ["that's enough video"]),
    ]
    static let nothing = "nothing for the camera"

    static let sentences: [(String, String)] = [
        ("let me control everything myself", "photographer controls everything by hand"), ("you decide on the settings", "camera decides all settings"), ("I'll set the aperture and you do the rest", "photographer sets the aperture, camera the rest"),
        ("I want to see the water blur", "show movement as blur"), ("the waterfall should look like silk", "show movement as blur"), ("there is no detail in the dark parts", "brighter picture"), ("the highlights are gone", "darker picture"),
        ("her dress is burning out", "darker picture"), ("I want the coffee beans hanging in the air", "freeze movement"), ("the back of the plate is out of focus", "more of the scene sharp"), ("only the front berry should be sharp", "blurrier background"),
        ("lift her off the background a bit", "blurrier background"), ("it's all a bit gloomy", "brighter picture"), ("there's too much grain in this", "less grain"), ("it feels a little sterile, make it cozier", "warmer colors"),
        ("we just moved into the shade", "white balance for shade"), ("we turned on the tungsten lamps", "white balance for tungsten lamps"), ("I'm on strobes now", "white balance for flash"), ("that's a good one, hold on to it", "mark the photo as good"),
        ("that one's no good", "mark the photo as bad"), ("her eyes are closed in this one, get rid of it", "mark the photo as bad"), ("which of these two is better, put them up together", "compare photos side by side"), ("can I read the label on that bottle up close", "zoom into the photo"),
        ("show me the frame before that", "previous photo"), ("what does the camera see right now", "live view"), ("did we get any lint on the jacket", "look for dust and hair in the photo"), ("we're done with this plate, on to dessert", "start the next set"),
        ("everything after this should match this photo", "make this photo the reference"), ("oops, that was wrong", "undo"), ("get this moment", "take a photo"), ("quick, before the foam is gone", "take a photo"), ("that's enough video", "stop recording"),
        ("she needs more powder on her nose", nothing), ("can you move the fork to the right", nothing), ("this tomato looks sad", nothing), ("where did you put the clamps", nothing), ("I think we should order pizza", nothing), ("chin up a little", nothing),
        ("that jacket is too big", nothing), ("the glass is dirty, wipe it please", nothing), ("turn the music down", nothing), ("it's really bright outside today", nothing), ("the battery grip is in the bag", nothing), ("my client arrives at three", nothing),
        ("we need more parsley", nothing), ("put the lamp a bit higher", nothing), ("did you charge the batteries", nothing), ("look over my shoulder", nothing), ("relax your hands", nothing), ("that sauce is getting cold", nothing), ("can we open a window", nothing),
        ("the next model comes at noon", nothing), ("I love that color on you", nothing), ("is the oven still on", nothing), ("hold the reflector closer to her face", nothing), ("it was so expensive", nothing), ("don't step on the cable", nothing), ("take the blue chair away", nothing),
    ]

    static let short = "A photographer talks during a shoot. Choose what the camera app should do. Most talk on a set is between people, about props, food, clothes, lamps, poses or the day: then choose \"\(nothing)\"."
    static let long = short + "\nExamples:\n" + wishes.map { "\"\($0.says[0])\": \($0.name)" }.joined(separator: "\n") + "\n\"the plate is too hot\": \(nothing)\n\"turn your head to the left\": \(nothing)\n\"pass me the tape\": \(nothing)"
    static let about = "You sort sentences from a photo shoot. Is this sentence a wish about the photo, the camera settings or the camera app, or is it about people, props, food, lamps, the room or the day?"

    @available(macOS 27, *)
    private func choose(_ text: String, from names: [String], _ task: String) async -> (String, Double) {
        let began = ContinuousClock.now
        let session = LanguageModelSession(instructions: task)
        guard let form = try? GenerationSchema(root: DynamicGenerationSchema(name: "Choice", anyOf: names), dependencies: []) else { return ("no form", 0) }
        let answer = try? await session.respond(to: "\"\(text)\"", schema: form, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 30)).content.value(String.self)
        return (answer ?? "no answer", (ContinuousClock.now - began) / .seconds(1))
    }

    /// By the meaning of the whole sentence, without a language model.
    private func nearest(_ text: String, _ space: NLEmbedding) -> (String, Double) {
        var best = ("none", 9.0)
        for wish in Self.wishes { for way in wish.says + [wish.name] {
            let distance = space.distance(between: text.lowercased(), and: way.lowercased())
            if distance < best.1 { best = (wish.name, distance) }
        } }
        return best
    }

    @Test func comparesWays() async throws {
        guard #available(macOS 27, *), SystemLanguageModel.default.isAvailable else { return print("No language model") }
        let names = Self.wishes.map(\.name) + [Self.nothing], space = NLEmbedding.sentenceEmbedding(for: .english)
        var right = [0, 0, 0, 0], wrong = [0, 0, 0, 0], times: [[Double]] = [[], [], [], []]
        for (text, wanted) in Self.sentences {
            let a = await choose(text, from: names, Self.short), b = await choose(text, from: names, Self.long)
            let gate = await choose(text, from: ["about the photo or the camera", "about something else"], Self.about)
            let c = gate.0 == "about something else" ? (Self.nothing, gate.1) : (b.0, gate.1 + b.1)
            let began = ContinuousClock.now, near = space.map { nearest(text, $0) } ?? ("no space", 9), d = (near.0, (ContinuousClock.now - began) / .seconds(1))
            for (index, one) in [a, b, c, d].enumerated() {
                times[index].append(one.1)
                if one.0 == wanted { right[index] += 1 } else if one.0 != Self.nothing { wrong[index] += 1 }
            }
            func mark(_ found: String) -> String { found == wanted ? "+" : found == Self.nothing ? "o" : "- \(found)" }
            print("WISH \(text) => \(wanted) | short \(mark(a.0)) | long \(mark(b.0)) | gate \(gate.0 == "about something else" ? "else" : "photo") | nearest \(String(format: "%.2f", near.1)) \(mark(near.0))")
        }
        for (index, name) in ["short", "long", "gate and long", "nearest"].enumerated() {
            let sorted = times[index].sorted()
            print("WISH \(name): right \(right[index]) of \(Self.sentences.count), a wrong command \(wrong[index]), middle \(String(format: "%.2f", sorted[sorted.count / 2])) s, longest \(String(format: "%.2f", sorted.last ?? 0)) s")
        }
    }
}
#endif
