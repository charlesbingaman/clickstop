import Assist
import AVFoundation
import Foundation
import Speech
import Words

enum VoiceFault: LocalizedError {
    case forbidden, language, noMicrophone, busy(String), ended

    var errorDescription: String? {
        switch self {
        case .forbidden: loc("Clickstop may not use the microphone.")
        case .language: loc("This Mac has no speech recognition for English yet.")
        case .noMicrophone: loc("No microphone is connected.")
        case .busy(let name): loc("\u{201C}\(name)\u{201D} cannot be used now.")
        case .ended: loc("The speech recognition stopped.")
        }
    }
}

/// Turns sound into words, with the Mac's own speech recognition.
@available(macOS 26, *)
@MainActor
final class SpeechReader {
    /// A sentence so far, and whether it is over.
    typealias Words = (words: [HeardWord], isFinal: Bool)

    private let names: [String]
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?

    init(names: [String]) { self.names = names }

    func open(fetching: @escaping @MainActor (Double) -> Void) async throws -> (VoiceControl.Speech, AsyncThrowingStream<Words, any Error>) {
        guard let locale = await Self.english() else { throw VoiceFault.language }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.audioTimeRange])
        // Nothing to fetch on most Macs. Otherwise Apple's language file comes once, and then works without a network.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            let progress = request.progress
            let telling = Task {
                while !Task.isCancelled {
                    fetching(progress.fractionCompleted)
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
            defer { telling.cancel() }
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw VoiceFault.language }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings[.general] = names + [
            "ISO", "aperture", "f 2.8", "f 5.6", "f 8", "f 11", "shutter", "1/100", "1/125", "1/250", "one hundredth of a second", "stops down", "stops up", "a stop brighter", "a third of a stop", "wide open", "kelvin",
            "next set", "take a photo", "compare", "reject", "reference", "stop listening",
        ]
        try? await analyzer.setContext(context)
        // Otherwise the first sentence waits until everything is loaded.
        try await analyzer.prepareToAnalyze(in: format)
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        (self.analyzer, self.input) = (analyzer, input)
        try await analyzer.start(inputSequence: stream)
        let words = AsyncThrowingStream<Words, any Error> { words in
            let reading = Task {
                do {
                    for try await result in transcriber.results { words.yield((Self.words(in: result), result.isFinal)) }
                    words.finish()
                } catch {
                    words.finish(throwing: error)
                }
            }
            words.onTermination = { _ in reading.cancel() }
        }
        return (VoiceControl.Speech(format: format, write: { moment in if moment.sound.frameLength > 0 { input.yield(AnalyzerInput(buffer: moment.sound)) } },
                                    finish: { Task { try? await analyzer.finalize(through: nil) } }), words)
    }

    private nonisolated static func words(in result: SpeechTranscriber.Result) -> [HeardWord] {
        HeardWord.words(in: result.text.runs.map { run in
            let time = run.audioTimeRange ?? result.range
            return (String(result.text[run.range].characters), time.start.seconds, time.end.seconds)
        })
    }

    /// The commands are English, whatever language the Mac speaks. An English that is on the Mac already goes before
    /// the exact one of the region, which may have to be fetched first.
    private static func english() async -> Locale? {
        let american = Locale(identifier: "en-US"), isEnglish = Locale.current.language.languageCode?.identifier == "en"
        var wanted: [String] = []
        for locale in isEnglish ? [Locale.current, american] : [american] {
            if let known = await SpeechTranscriber.supportedLocale(equivalentTo: locale) { wanted.append(known.identifier(.bcp47)) }
        }
        let here = await SpeechTranscriber.installedLocales.filter { $0.language.languageCode?.identifier == "en" }
        for id in wanted { if let found = here.first(where: { $0.identifier(.bcp47) == id }) { return found } }
        return here.first ?? wanted.first.map { Locale(identifier: $0) }
    }

    func close() async {
        input?.finish()
        await analyzer?.cancelAndFinishNow()
        (analyzer, input) = (nil, nil)
    }
}
