import Assist
import Foundation
#if compiler(>=6.4)
import FoundationModels
#endif

/// Asks the language model that macOS brings along what was meant by a sentence that the fixed rules do not know.
/// It works on this Mac, takes about a second, and needs Apple Intelligence.
@MainActor
final class SpeechMind {
    /// Loaded before the first question, and new for each one, so that no sentence colors the next.
    private var next: Any?

    var isReady: Bool {
        #if compiler(>=6.4)
        if #available(macOS 27, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    func warmUp() {
        #if compiler(>=6.4)
        if #available(macOS 27, *), isReady, next == nil {
            let session = LanguageModelSession(instructions: PlainWords.task)
            session.prewarm()
            next = session
        }
        #endif
    }

    /// Nil if there is no answer that can be believed. Empty if the words were only talk.
    func read(_ text: String) async -> [SpokenCommand]? {
        #if compiler(>=6.4)
        guard #available(macOS 27, *), isReady, PlainWords.isWorthAsking(text) else { return nil }
        warmUp()
        guard let session = next as? LanguageModelSession, let form = try? Self.form() else { return nil }
        next = nil
        defer { warmUp() }
        let answering = Task { () -> [PlainWords.Step]? in
            guard let answer = try? await session.respond(to: text, schema: form, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 200)).content,
                  let steps = try? answer.value([GeneratedContent].self, forProperty: "steps") else { return nil }
            return steps.map { step in PlainWords.Step((try? step.value(String.self, forProperty: "action")) ?? "", (try? step.value(String.self, forProperty: "value")) ?? "") }
        }
        // Later than that, nobody knows any more what it belongs to.
        let limit = Task {
            try? await Task.sleep(for: .seconds(4))
            answering.cancel()
        }
        defer { limit.cancel() }
        let steps = await withTaskCancellationHandler { await answering.value } onCancel: { answering.cancel() }
        guard let steps, !Task.isCancelled else { return nil }
        return PlainWords.commands(steps, heard: text)
        #else
        return nil
        #endif
    }

    #if compiler(>=6.4)
    @available(macOS 27, *)
    private static func form() throws -> GenerationSchema {
        let step = DynamicGenerationSchema(name: "Step", properties: [
            .init(name: "action", description: "What to do", schema: DynamicGenerationSchema(name: "Action", anyOf: PlainWords.names)),
            .init(name: "value", description: "The value exactly as it was said, or empty", schema: DynamicGenerationSchema(type: String.self)),
        ])
        let steps = DynamicGenerationSchema(arrayOf: step, minimumElements: 0, maximumElements: 10)
        return try GenerationSchema(root: DynamicGenerationSchema(name: "Order", properties: [.init(name: "steps", description: "One for each thing the photographer wants. Empty if it was only talk", schema: steps)]), dependencies: [])
    }
    #endif
}
