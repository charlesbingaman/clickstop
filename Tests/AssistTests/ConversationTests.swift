import Testing
@testable import Assist

/// Sentences as they arrive from the Mac's speech recognition, word by word and with the time of each word.
@Suite struct ConversationTests {
    /// Three words a second.
    private func words(_ text: String, at start: Double) -> [HeardWord] {
        text.split(separator: " ").enumerated().map { HeardWord(String($1), start + Double($0) * 0.33, start + Double($0) * 0.33 + 0.3) }
    }

    /// As it arrives: one word more each time, and then the whole once more.
    private func say(_ text: String, at start: Double, to talk: inout Conversation) -> Conversation.Result {
        let all = words(text, at: start)
        var early: [SpokenCommand] = []
        for count in all.indices { early += talk.hear(Array(all[...count]), isFinal: false).commands }
        var result = talk.hear(all, isFinal: true)
        result.commands = early + result.commands
        return result
    }

    // MARK: The loop

    /// The Mac said "Compare", heard itself a second later, and began again without an end.
    @Test func doesNotObeyItself() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera, compare.", at: 1, to: &talk).commands == [.act(.compare)])
        for round in 0..<20 {
            let start = 3 + Double(round) * 3
            talk.speaks("Compare", at: start)
            talk.isSilent(at: start + 0.6)
            // Through the speaker and the microphone it comes a little later than it was said.
            #expect(say("Compare.", at: start + 0.25, to: &talk).commands.isEmpty, "Round \(round)")
        }
    }

    /// The same, if the end of the Mac's sentence was told far too early.
    @Test func doesNotObeyALateEcho() {
        for needsName in [true, false] {
            var talk = Conversation(name: "Camera", needsName: needsName)
            #expect(say(needsName ? "Camera, compare." : "Compare", at: 1, to: &talk).commands == [.act(.compare)])
            talk.speaks("Compare", at: 3)
            talk.isSilent(at: 3.1)
            #expect(say("Compare.", at: 4.5, to: &talk).commands.isEmpty)
        }
    }

    /// An answer that contains the name must not call the app.
    @Test func doesNotCallItself() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera, shoot.", at: 1, to: &talk).commands == [.shoot])
        talk.speaks("No camera. Shoot", at: 3)
        talk.isSilent(at: 4)
        let result = say("No camera shoot", at: 3.2, to: &talk)
        #expect(result.commands.isEmpty && !result.isMeant)
    }

    /// Two voices at once arrive late, and as one sentence.
    @Test func hearsStopWithinItsOwnAnswer() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera, f4, ISO 800", at: 1, to: &talk).commands.count == 2)
        talk.speaks("f 4. ISO 800. one over 200", at: 3)
        talk.isSilent(at: 7)
        #expect(talk.hear(words("F slash 4, ISO 800 stop one slash200 daylight.", at: 3.2), isFinal: true).commands == [.halt])
        // Its own "stop" is none.
        talk.speaks("1 stop brighter", at: 10)
        talk.isSilent(at: 12)
        #expect(say("One stop brighter", at: 10.2, to: &talk).commands.isEmpty)
    }

    /// The text goes on growing behind a breath, and every order is handed out once, as soon as it is complete.
    @Test func goesOnAfterABreath() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(talk.hear(words("Camera, f/2.8,", at: 0), isFinal: false).isWaiting)
        #expect(talk.breathes().commands == [.change(.aperture, "2.8")])
        #expect(talk.breathes().commands.isEmpty)
        // Nothing is left to wait for, so nobody has to end the sentence.
        #expect(!talk.hear(words("Camera, f/2.8,", at: 0), isFinal: false).isWaiting)
        let more = words("Camera, f/2.8,", at: 0) + words("ISO 400.", at: 2)
        #expect(talk.hear(more, isFinal: false).isWaiting)
        let next = talk.breathes()
        #expect(next.commands == [.change(.iso, "400")] && !next.isWaiting)
        #expect(talk.hear(more + words("1/100th of a second", at: 4.5), isFinal: true).commands == [.change(.shutterSpeed, "1/100")])
    }

    /// What was read too early is put right.
    @Test func correctsAValueReadAtABreath() {
        var talk = Conversation(name: "Camera", needsName: true)
        _ = talk.hear(words("Camera, ISO 40", at: 0), isFinal: false)
        _ = talk.breathes()
        #expect(talk.hear(words("Camera, ISO 400.", at: 0), isFinal: true).commands == [.change(.iso, "400")])
    }

    /// The name of a set, and what is still unclear, waits for the end of the sentence.
    @Test func waitsForAName() {
        var talk = Conversation(name: "Camera", needsName: true)
        _ = talk.hear(words("Camera, next set Li", at: 0), isFinal: false)
        let result = talk.breathes()
        #expect(result.commands.isEmpty && result.isWaiting)
        #expect(talk.hear(words("Camera, next set lipstick.", at: 0), isFinal: true).commands == [.nextSet("Lipstick")])
        _ = talk.hear(words("Camera, ISO 400 and the wobbly thing", at: 10), isFinal: false)
        #expect(talk.breathes().commands.isEmpty)
    }

    /// After a breath within "ISO, eight hundred" the Mac writes the number twice.
    @Test func readsANumberWrittenTwiceOnce() {
        var talk = Conversation(name: "Camera", needsName: true)
        let result = talk.hear(words("Camera ISO 800. 800.", at: 0), isFinal: true)
        #expect(result.commands == [.change(.iso, "800")] && result.unclear.isEmpty)
        #expect(talk.hear(words("Camera ISO 800 800.", at: 20), isFinal: true).commands == [.change(.iso, "800")])
        #expect(talk.hear(words("Camera ISO 800, 800.", at: 30), isFinal: true).commands.count == 2)
        #expect(talk.hear(words("Camera ISO 125, 1/125", at: 40), isFinal: true).commands.count == 2)
    }

    /// Talk that sounds like commands cannot keep it awake.
    @Test func fallsAsleep() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera, next photo", at: 0, to: &talk).commands == [.act(.next)])
        var times: [Double] = []
        for start in stride(from: 4.0, to: 60, by: 4) where !say("next", at: start, to: &talk).commands.isEmpty { times.append(start) }
        #expect(times.first == 4 && times.last! <= 16 && times.count <= 4, "\(times)")
    }

    // MARK: Once

    @Test func obeysOnce() {
        var talk = Conversation(name: "Camera", needsName: true)
        let all = words("Camera, compare and zoom", at: 0)
        #expect(talk.hear(all, isFinal: false).isWaiting)
        #expect(talk.pauses().commands == [.act(.compare), .act(.zoom)])
        #expect(talk.pauses().commands.isEmpty)
        // Written in another way at the end, it is still the same sentence.
        #expect(talk.hear(words("Camera. Compare, and zoom in.", at: 0), isFinal: true).commands.isEmpty)
        // And if the same words came a second time, they were said only once.
        #expect(talk.hear(all, isFinal: true).commands.isEmpty)
        #expect(say("Camera, compare", at: 5, to: &talk).commands == [.act(.compare)])
    }

    @Test func correctsAValue() {
        var talk = Conversation(name: "Camera", needsName: true)
        _ = talk.hear(words("Camera, f 2.8 ISO 100", at: 0), isFinal: false)
        #expect(talk.pauses().commands == [.change(.aperture, "2.8"), .change(.iso, "100")])
        #expect(talk.hear(words("Camera, f2.8, ISO 1600 and shoot.", at: 0), isFinal: true).commands == [.change(.iso, "1600"), .shoot])
        _ = talk.hear(words("Camera, one stop down", at: 10), isFinal: false)
        #expect(talk.pauses().commands == [.stops(nil, -1)])
        #expect(talk.hear(words("Camera, two stops down", at: 10), isFinal: true).commands == [.stops(nil, -1)])
    }

    // MARK: Without the name

    @Test func goesOnWithoutTheName() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("two stops down", at: 0, to: &talk).lacksName)
        #expect(say("Camera, two stops down", at: 2, to: &talk).commands == [.stops(nil, -2)])
        #expect(say("Mark that one.", at: 5, to: &talk).commands == [.act(.flag(.pick))])
        #expect(!say("That's a nice one, isn't it?", at: 8, to: &talk).isMeant)
        #expect(say("next", at: 40, to: &talk).commands.isEmpty)
        // Only the name, and then the order.
        #expect(say("Hey camera", at: 50, to: &talk).commands.isEmpty)
        #expect(say("ISO 400", at: 53, to: &talk).commands == [.change(.iso, "400")])
        // The name at the end.
        #expect(say("Take a photo, camera", at: 80, to: &talk).commands == [.shoot])
    }

    /// The Mac may cut a sentence into pieces.
    @Test func putsPiecesTogether() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera.", at: 0, to: &talk).commands.isEmpty)
        #expect(say("It's too dark.", at: 1, to: &talk).commands == [.stops(nil, 2.0 / 3)])
        #expect(say("Camera, F 2.8.", at: 20, to: &talk).commands == [.change(.aperture, "2.8")])
        #expect(say("No, F 4.", at: 21.2, to: &talk).commands == [.change(.aperture, "4")])
        #expect(say("Camera, F1.4, 18000th.", at: 40, to: &talk).commands == [.change(.aperture, "1.4"), .change(.shutterSpeed, "1/8000")])
        #expect(say("ISO 100.", at: 41.5, to: &talk).commands == [.change(.iso, "100")])
    }

    /// The word after a long pause can begin, as the Mac tells it, right behind the last one.
    @Test func measuresThePauseToTheEndOfAWord() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera, compare", at: 0, to: &talk).commands == [.act(.compare)])
        #expect(talk.hear([HeardWord("Next.", 0.7, 30)], isFinal: true).commands.isEmpty)
    }

    /// Someone thinks about the value.
    @Test func waitsForTheValue() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera, f8, aperture", at: 0, to: &talk).commands == [.change(.aperture, "8")])
        #expect(say("two point eight", at: 3, to: &talk).commands == [.change(.aperture, "2.8")])
        let result = say("Camera, ISO", at: 20, to: &talk)
        #expect(result.commands.isEmpty && result.unclear.isEmpty)
        #expect(say("four hundred and shoot", at: 22.5, to: &talk).commands == [.change(.iso, "400"), .shoot])
    }

    // MARK: Stop

    @Test func stops() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera, take ten photos", at: 0, to: &talk).commands.count == 10)
        talk.isBusy = true
        // At once, while the sentence may still go on.
        #expect(talk.hear(words("stop", at: 4), isFinal: false).commands == [.halt])
        #expect(talk.hear(words("Stop.", at: 4), isFinal: true).commands.isEmpty)
        talk.isBusy = false
        // Then it is quiet, until its name is said.
        #expect(say("next", at: 6, to: &talk).commands.isEmpty)
        #expect(say("stop", at: 60, to: &talk).commands.isEmpty)
        #expect(say("stop listening", at: 70, to: &talk).commands == [.stopListening])
    }

    /// While the Mac speaks.
    @Test func canBeInterrupted() {
        for words in ["stop", "be quiet", "Camera, stop", "Camera, be quiet"] {
            var talk = Conversation(name: "Camera", needsName: true)
            _ = say("Camera, f8", at: 0, to: &talk)
            talk.speaks("Aperture f/8", at: 2)
            #expect(say(words, at: 2.5, to: &talk).commands.count == 1, "\(words)")
        }
        var talk = Conversation(name: "Camera", needsName: true)
        _ = say("Camera, f8", at: 0, to: &talk)
        talk.speaks("Aperture f/8", at: 2)
        #expect(talk.hear([HeardWord("Aperture", 2.1, 2.5), HeardWord("camera,", 2.5, 2.9), HeardWord("f8", 2.9, 3.1), HeardWord("shoot", 3.1, 3.5)], isFinal: true).commands == [.shoot])
    }

    /// What was said before it is not wanted any more.
    @Test func stopsWhatWasJustSaid() {
        var talk = Conversation(name: "Camera", needsName: true)
        #expect(say("Camera, take a photo, no, stop", at: 0, to: &talk).commands == [.halt])
        #expect(say("Camera, f8, cancel that", at: 10, to: &talk).commands == [.halt])
        #expect(say("Camera, stop down", at: 20, to: &talk).commands == [.stops(.aperture, -1)])
    }

    /// The Mac tells the time of each piece of a sentence, and a piece is not always a word.
    @Test func putsWordsTogether() {
        let words = HeardWord.words(in: [("Camera,", 0, 0.7), (" f", 0.8, 1), ("2.8", 1, 1.6), (" ISO 400", 2, 2.8)])
        #expect(words.map(\.text) == ["Camera,", "f2.8", "ISO", "400"])
        #expect(words[1] == HeardWord("f2.8", 0.9, 1.6))
        #expect(words[3].start > 2.3 && words[3].end == 2.8)
    }

    // MARK: Several in one sentence

    /// What a photographer wanted to say, as the Mac may write it.
    @Test(arguments: ["camera f2.8 iso400 1/100th of a second", "Camera, F 2.8, ISO 400, 100th of a second.", "Camera, aperture 2.8, ISO 400, 100th of a second.", "camera f two point eight iso four hundred one one hundredth of a second"])
    func setsThreeAtOnce(_ text: String) {
        var talk = Conversation(name: "Camera", needsName: true)
        let result = say(text, at: 0, to: &talk)
        #expect(result.commands == [.change(.aperture, "2.8"), .change(.iso, "400"), .change(.shutterSpeed, "1/100")])
        #expect(result.unclear.isEmpty)
    }

    @Test func saysWhichPartIsUnclear() {
        var talk = Conversation(name: "Camera", needsName: true)
        var result = say("Camera, f8, ISO banana and one hundredth of a second", at: 0, to: &talk)
        #expect(result.commands == [.change(.aperture, "8"), .change(.shutterSpeed, "1/100")])
        #expect(result.unclear == ["iso banana"])
        result = say("The camera is over there next to the door", at: 20, to: &talk)
        #expect(result.commands.isEmpty)
        #expect(result.unclear.isEmpty && !result.isMeant, "Only talk about it")
    }
}
