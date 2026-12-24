import AppKit
import AVFoundation

/// The Mac's voice and its short sounds. It tells when it begins and ends to speak, because the microphone hears that, too.
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    /// What it says now, and nil once it is silent.
    var onChange: (String?) -> Void = { _ in }

    private let synthesizer = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private var trial: Task<Void, Never>?
    private var pieces: DemoEcho.Pieces?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { current != nil }

    func say(_ words: String) {
        stop()
        // "⅓ stop" is read out as a sign otherwise.
        let text = words.replacingOccurrences(of: "⅓", with: " a third of a").replacingOccurrences(of: "⅔", with: " two thirds of a").replacingOccurrences(of: "°", with: " degrees")
            // "f slash 4, one slash 200" takes long and sounds like a web address.
            .replacingOccurrences(of: "f/", with: "f ").replacingOccurrences(of: #"\b1/(?=\d)"#, with: "one over ", options: .regularExpression)
        let utterance = AVSpeechUtterance(string: text)
        current = utterance
        if DemoVoice.shared != nil { return whisper(utterance, text) }
        onChange(text)
        synthesizer.speak(utterance)
    }

    func stop() {
        guard let current else { return }
        synthesizer.stopSpeaking(at: .immediate)
        trial?.cancel()
        DemoVoice.echo.clear()
        ended(current)
    }

    func play(_ sound: String) { if DemoVoice.shared == nil { NSSound(named: sound)?.play() } }

    private func ended(_ utterance: AVSpeechUtterance) {
        // Another sentence may have begun meanwhile.
        guard current === utterance else { return }
        current = nil
        onChange(nil)
    }

    /// In a try-out it has only been written down then, and is still to be heard.
    private func finished(_ utterance: AVSpeechUtterance) { if DemoVoice.shared == nil { ended(utterance) } else if current === utterance { pieces?.finish() } }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { MainActor.assumeIsolated { finished(utterance) } }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { MainActor.assumeIsolated { finished(utterance) } }

    /// In a try-out nothing is heard in the room. The voice goes straight into the simulated microphone, as it would through the air.
    private func whisper(_ utterance: AVSpeechUtterance, _ text: String) {
        let pieces = DemoEcho.Pieces()
        self.pieces = pieces
        synthesizer.write(utterance) { buffer in
            guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return pieces.finish() }
            pieces.add(buffer)
        }
        trial = Task {
            for _ in 0..<500 where !pieces.isWhole { try? await Task.sleep(for: .milliseconds(10)) }
            guard !Task.isCancelled else { return }
            onChange(text)
            try? await Task.sleep(for: .seconds(DemoVoice.echo.play(pieces)))
            if !Task.isCancelled { ended(utterance) }
        }
    }
}
