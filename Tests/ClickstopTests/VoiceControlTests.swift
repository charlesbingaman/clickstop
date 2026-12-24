import Assist
import AVFoundation
import Cameras
import Foundation
import Testing
@testable import Clickstop

/// Sound reaches the speech recognition whatever the microphone does. No microphone is opened here.
@Suite struct VoiceControlTests {
    private let wanted = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!

    /// Half a second in pieces of a fiftieth, as a microphone sends it: one sample of every channel after the other.
    private func pieces(rate: Double, channels: Int, only: Int? = nil) -> [[Float]] {
        let step = Int(rate / 50)
        return (0..<25).map { piece in
            (0..<step).flatMap { frame -> [Float] in
                let sample = Float(sin(2 * Double.pi * 440 * Double(piece * step + frame) / rate)) * 0.5
                return (0..<channels).map { only == nil || only == $0 ? sample : 0 }
            }
        }
    }

    private func loudest(_ sound: AVAudioPCMBuffer) -> Int {
        guard let samples = sound.int16ChannelData?[0] else { return 0 }
        return (0..<Int(sound.frameLength)).map { abs(Int(samples[$0])) }.max() ?? 0
    }

    /// AirPods play music at 48000 Hz, and go down to 24000 Hz a moment after something listens to them.
    @Test func goesOnWhenAHeadsetChangesItsRate() {
        let converter = SoundConverter(to: wanted)
        for (rate, channels, kind) in [(48000.0, 2, "48000 Hz, 2 channels"), (24000.0, 1, "24000 Hz, 1 channel")] {
            var frames = 0, peak = 0
            for piece in pieces(rate: rate, channels: channels) {
                guard let (sound, loudness, length) = converter.convert(piece, channels: channels, rate: rate) else {
                    Issue.record("Nothing came out at \(rate) Hz")
                    continue
                }
                #expect(!loudness.isSilence)
                #expect(abs(length - 0.02) < 0.0001)
                frames += Int(sound.frameLength)
                peak = max(peak, loudest(sound))
            }
            #expect(converter.kind == kind)
            // Half a second at 16000 Hz, less the little that the filter holds back.
            #expect((7700...8100).contains(frames), "\(frames) frames came out at \(rate) Hz")
            // Half as loud as it gets.
            #expect((14000...18500).contains(peak), "The loudest sample at \(rate) Hz was \(peak)")
        }
    }

    @Test func findsTheOneChannelWithAMicrophone() {
        let converter = SoundConverter(to: wanted)
        var peak = 0
        for piece in pieces(rate: 48000, channels: 18, only: 7) {
            let result = converter.convert(piece, channels: 18, rate: 48000)
            #expect(result?.loudness.isSilence == false)
            peak = max(peak, result.map { loudest($0.sound) } ?? 0)
        }
        #expect(peak > 14000)
        #expect(converter.kind == "48000 Hz, 18 channels")
    }

    @Test func knowsZerosFromAQuietRoom() {
        let converter = SoundConverter(to: wanted)
        #expect(converter.convert(Array(repeating: 0, count: 960), channels: 1, rate: 48000)?.loudness.isSilence == true)
        #expect(converter.convert((0..<960).map { $0.isMultiple(of: 2) ? 0.0005 : -0.0005 }, channels: 1, rate: 48000)?.loudness.isSilence == false)
    }

    /// Saved before there was a choice of microphone.
    @Test func keepsTheChoicesOfAnOlderVersion() throws {
        let old = #"{"needsName":false,"stops":"iso","name":"Jarvis","answer":"The Mac Says It"}"#
        let choices = try JSONDecoder().decode(VoiceControl.Choices.self, from: Data(old.utf8))
        #expect(choices.microphone == nil)
        #expect(!choices.needsName)
        #expect(choices.name == "Jarvis")
        #expect(choices.answer == .voice)
        #expect(choices.stops == .iso)
    }
}
