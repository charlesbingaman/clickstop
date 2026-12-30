import CoreVideo
import Foundation
import Library
import Vision
#if compiler(>=6.4)
import FoundationModels
#endif

/// Says what can be seen in a photo, with the models that macOS brings along. Nothing leaves the Mac.
enum PhotoTeller {
    enum Fault: Error {
        /// The model is still being loaded by macOS, or Apple Intelligence is off.
        case notReady
        case noPicture
    }

    /// Whole captions need the model that can see, which came with macOS 27. Older ones only get keywords.
    static var writesCaptions: Bool {
        #if compiler(>=6.4)
        if #available(macOS 27, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    static func describe(_ record: PhotoRecord) async throws -> PhotoDescription {
        guard let file = record.shown, let picture = autoreleasepool(invoking: { PhotoDecoder.surface(of: file, isPreview: true) })?.shrunk(to: 1024) else { throw Fault.noPicture }
        let faces = PhotoChecker.looks(in: picture)
        var description: PhotoDescription?
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            guard SystemLanguageModel.default.isAvailable else { throw Fault.notReady }
            description = try await tell(picture, hasFaces: !faces.isEmpty, isSmiling: faces.first?.isSmiling)
        }
        #endif
        var words = description ?? PhotoDescription(caption: "", keywords: kinds(in: picture))
        words.gazes = faces.map(\.gaze)
        words.hasClosedEyes = faces.contains(where: \.hasClosedEyes)
        return words
    }

    /// What kind of thing it is, from the long list that Vision knows.
    private static func kinds(in picture: Picture) -> [String] {
        let request = VNClassifyImageRequest()
        try? VNImageRequestHandler(cvPixelBuffer: picture.buffer).perform([request])
        return (request.results ?? []).filter { $0.hasMinimumPrecision(0.7, forRecall: 0.2) }.prefix(12).map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
    }

    #if compiler(>=6.4)
    private static let task = """
        You describe photos for a photographer's archive of product, food and portrait shoots. Say only what can be seen. \
        Never guess names, brands you cannot read, places, jobs, feelings or relationships. Write person, people or child, never man or woman. \
        Use plain American English.
        """

    /// Nil if the model does not want to describe this photo. Then the keywords of Vision have to do.
    @available(macOS 27, *)
    private static func tell(_ picture: Picture, hasFaces: Bool, isSmiling: Bool?) async throws -> PhotoDescription? {
        let session = LanguageModelSession(instructions: task)
        do {
            let answer = try await session.respond(schema: form(), options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 400)) {
                "Describe this photo."
                Attachment(picture.buffer)
            }.content
            func list(_ name: String) -> [String] { (try? answer.value([String].self, forProperty: name)) ?? [] }
            func text(_ name: String) -> String { (try? answer.value(String.self, forProperty: name)) ?? "" }
            let details = list("clothing") + [text("setting")] + (isSmiling == true ? ["smiling"] : []) + list("colors")
            // The model says "smiling" for nearly every face. The width of the mouth knows better.
            func isTrue(_ word: String) -> Bool { isSmiling != false || !["smil", "laugh", "grin", "happy"].contains(where: word.lowercased().contains) }
            // "Calm" may be said of the sea, but not of a person.
            func isSeen(_ word: String) -> Bool { !hasFaces || !PhotoDescription.isFeeling(word) }
            func plain(_ caption: String) -> String { hasFaces ? PhotoDescription.withoutFeelings(caption) : caption }
            return PhotoDescription(caption: plain(PhotoDescription.withoutGuesses(text("caption"))),
                                    keywords: list("keywords").filter(isTrue).map(PhotoDescription.withoutGuesses).filter(isSeen), details: details.filter(isTrue).filter(isSeen))
        } catch let error as LanguageModelError {
            switch error {
            case .guardrailViolation, .refusal, .unsupportedLanguageOrLocale: return nil
            default: throw error
            }
        }
    }

    @available(macOS 27, *)
    private static func form() throws -> GenerationSchema {
        let text = DynamicGenerationSchema(type: String.self)
        func field(_ name: String, _ about: String, _ kind: DynamicGenerationSchema) -> DynamicGenerationSchema.Property { .init(name: name, description: about, schema: kind) }
        func list(_ least: Int, _ most: Int) -> DynamicGenerationSchema { DynamicGenerationSchema(arrayOf: text, minimumElements: least, maximumElements: most) }
        var fields = [field("caption", "One sentence that says what is in the photo", text),
                      field("keywords", "Different single words or short terms someone would search for: things, materials, activity, kind of photo", list(4, 10)),
                      field("clothing", "Each piece of clothing with its color, such as red dress. Empty if nobody is in the photo", list(0, 6))]
        fields.append(field("setting", "What the background shows, such as white backdrop, kitchen shelves, street at night. Empty if the place cannot be seen", text))
        fields.append(field("colors", "The main things with their color, such as blue wall, green bottle", list(1, 5)))
        return try GenerationSchema(root: DynamicGenerationSchema(name: "Photo", properties: fields), dependencies: [])
    }
    #endif
}
