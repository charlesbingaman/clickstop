import Foundation
import Testing
@testable import Assist

@Suite struct HearingTests {
    /// As loud as the given decibels.
    private func sound(_ decibels: Double) -> Loudness { Loudness(middle: Float(pow(10, decibels / 20)), peak: Float(pow(10, decibels / 20)) * 3) }

    /// What is wrong after sounds of a tenth of a second each.
    private func trouble(_ sounds: [Loudness], wordsAt: Set<Int> = []) -> Hearing.Trouble? {
        var hearing = Hearing(at: 0)
        for (index, sound) in sounds.enumerated() {
            hearing.heard(sound, for: 0.1, at: Double(index) * 0.1)
            if wordsAt.contains(index) { hearing.understood() }
        }
        return hearing.trouble(at: Double(sounds.count) * 0.1)
    }

    /// Two seconds of a room, then words of a third of a second with short breaks.
    private func speech(room: Double, voice: Double, seconds: Int) -> [Loudness] {
        Array(repeating: sound(room), count: 20) + (0..<seconds * 10).map { sound($0 % 4 == 3 ? room : voice) }
    }

    @Test func measuresLoudness() {
        #expect(Loudness([Float]()).isSilence)
        #expect(Loudness([0, 0, 0]).meter == 0)
        #expect(abs(Loudness([0.1, -0.1, 0.1, -0.1]).decibels + 20) < 0.01)
        #expect(sound(-60).meter == 0 && sound(-10).meter == 1)
        #expect(sound(-36).meter > 0.4 && sound(-36).meter < 0.6)
    }

    @Test func noticesAMicrophoneThatSendsNothing() {
        let hearing = Hearing(at: 100)
        #expect(hearing.trouble(at: 102) == nil)
        #expect(hearing.trouble(at: 103.5) == .nothing)
    }

    @Test func noticesThePauseAfterAVoice() {
        for (room, voice) in [(-62.0, -30.0), (-45.0, -22.0)] {
            var hearing = Hearing(at: 0)
            for _ in 0..<20 { hearing.heard(sound(room), for: 0.1, at: 0) }
            #expect(hearing.pause == nil)
            for one in speech(room: room, voice: voice, seconds: 6).dropFirst(20) { hearing.heard(one, for: 0.1, at: 0) }
            #expect((hearing.pause ?? 9) < 0.15, "Between words")
            for _ in 0..<8 { hearing.heard(sound(room), for: 0.1, at: 0) }
            #expect((hearing.pause ?? 0) > 0.75, "\(room)")
        }
        // Music without a break, and nobody who is louder.
        var hearing = Hearing(at: 0)
        for step in 0..<100 { hearing.heard(sound(step % 3 == 0 ? -34 : -30), for: 0.1, at: 0) }
        #expect(hearing.pause == nil)
    }

    @Test func givesAHeadsetMoreTime() {
        var hearing = Hearing(at: 0, patience: 8)
        #expect(hearing.trouble(at: 7) == nil && hearing.trouble(at: 9) == .nothing)
        for step in 0..<70 { hearing.heard(Loudness(middle: 0, peak: 0), for: 0.1, at: Double(step) / 10) }
        #expect(hearing.trouble(at: 7) == nil)
        for step in 70..<90 { hearing.heard(Loudness(middle: 0, peak: 0), for: 0.1, at: Double(step) / 10) }
        #expect(hearing.trouble(at: 9) == .silence)
    }

    @Test func noticesOneThatStops() {
        var hearing = Hearing(at: 0)
        hearing.heard(sound(-60), for: 0.1, at: 50)
        #expect(hearing.trouble(at: 52) == nil && hearing.trouble(at: 54) == .nothing)
        #expect(!hearing.isBroken(at: 51) && hearing.isBroken(at: 51.5))
        #expect(!Hearing(at: 0).isBroken(at: 60), "It never began")
    }

    @Test func noticesOneThatIsMuted() {
        #expect(trouble(Array(repeating: Loudness(middle: 0, peak: 0), count: 20)) == nil)
        #expect(trouble(Array(repeating: Loudness(middle: 0, peak: 0), count: 40)) == .silence)
        // It worked, and now nobody speaks: some send zeros then.
        #expect(trouble([sound(-40)] + Array(repeating: Loudness(middle: 0, peak: 0), count: 200)) == nil)
        #expect(trouble([sound(-40)] + Array(repeating: Loudness(middle: 0, peak: 0), count: 320)) == .silence)
    }

    @Test func aQuietRoomIsNoTrouble() {
        #expect(trouble(Array(repeating: sound(-70), count: 600)) == nil)
        #expect(trouble(Array(repeating: sound(-38), count: 600)) == nil, "A fan")
        #expect(trouble(Array(repeating: sound(-70), count: 100) + Array(repeating: sound(-50), count: 600)) == nil, "A fan that is turned on")
    }

    @Test func noticesSpeechWithoutWords() {
        #expect(trouble(speech(room: -65, voice: -30, seconds: 4)) == nil, "The first words take a moment")
        #expect(trouble(speech(room: -65, voice: -30, seconds: 8)) == .noWords)
        #expect(trouble(speech(room: -65, voice: -30, seconds: 8), wordsAt: [50, 80]) == nil)
        // A door, a cup, a step.
        #expect(trouble((0..<600).map { sound($0 % 25 == 0 ? -25 : -65) }) == nil)
    }

    @Test func findsTheChannelWithTheVoice() {
        var choice = VoiceChannel()
        #expect(choice.pick(from: [0.1, 0.2, 0.3], channels: 1) == [0.1, 0.2, 0.3])
        // Four channels, and the third has the microphone.
        let samples: [Float] = (0..<400).flatMap { [0, 0.0001, $0 % 2 == 0 ? 0.2 : -0.2, 0] }
        _ = choice.pick(from: samples, channels: 4)
        #expect(choice.channel == 2)
        #expect(choice.pick(from: samples, channels: 4).prefix(2) == [0.2, -0.2])
        // Two that hear the same: the first stays.
        var both = VoiceChannel()
        _ = both.pick(from: (0..<400).flatMap { _ in [Float(0.10), 0.12] }, channels: 2)
        #expect(both.channel == 0)
        #expect(both.pick(from: [], channels: 2).isEmpty)
    }
}
