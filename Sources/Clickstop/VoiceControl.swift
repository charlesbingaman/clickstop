import AppKit
import Assist
import AVFoundation
import Cameras
import Shoots
import Speech

/// Listens for commands, for hands that hold a reflector or a sauce bottle. The words are understood on this Mac,
/// and neither the sound nor the words are kept.
@MainActor
final class VoiceControl: ObservableObject {
    enum State: Equatable { case off, starting, listening, failed(String) }

    struct Choices: Codable, Equatable {
        enum Answer: String, Codable, CaseIterable { case none = "Nothing", sound = "A Sound", voice = "The Mac Says It" }

        /// Whether a command begins with the name. Without it, a crew that talks may set something off.
        var needsName = true
        var name = SpokenCommand.usualName
        /// An empty field means the usual one.
        var ownName: String { name.contains(where: \.isLetter) ? name : SpokenCommand.usualName }
        var answer = Answer.sound
        /// What "two stops down" turns while the exposure is manual.
        var stops = CameraSetting.aperture
    }

    @Published private(set) var state = State.off
    @Published var choices: Choices { didSet { if choices != oldValue, let data = try? JSONEncoder().encode(choices) { Storage.defaults.set(data, forKey: Self.key) } } }
    /// What is being said, once it is meant for the camera.
    @Published private(set) var hearing = ""
    /// What the last command did, or why nothing happened. It fades after a while.
    @Published private(set) var answer: (words: String, isDone: Bool)?

    weak var model: ShootingModel?

    private static let key = "voice"
    private var listening: Task<Void, Never>?
    private var pausing: Task<Void, Never>?
    private var forgetting: Task<Void, Never>?
    /// How much of the sentence that is being said was carried out already.
    private var used = 0
    private var sentence = ""
    /// Until then the name is not needed: someone said only the name, or goes on after a command.
    private var awakeUntil = ContinuousClock.now

    init() {
        choices = Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Choices.self, from: $0) } ?? Choices()
    }

    var isOn: Bool { state == .listening || state == .starting }
    static var isAvailable: Bool { if #available(macOS 26, *) { true } else { false } }

    func toggle() { isOn ? stop() : start() }

    func start() {
        guard !isOn else { return }
        guard #available(macOS 26, *) else { return state = .failed("Voice control needs macOS 26 or later.") }
        state = .starting
        answer = nil
        listening = Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                return state = .failed("Clickstop may not use the microphone. Allow it in System Settings, under Privacy & Security.")
            }
            let ear = Ear(names: [choices.ownName])
            do {
                let words = try await ear.listen()
                guard !Task.isCancelled else { return await ear.stop() }
                state = .listening
                for try await (text, isFinal) in words { hear(text, isFinal) }
                if !Task.isCancelled { state = .failed("The microphone went away. Turn voice control on again.") }
            } catch {
                if !Task.isCancelled { state = .failed(error.localizedDescription) }
            }
            await ear.stop()
        }
    }

    func stop() {
        listening?.cancel()
        pausing?.cancel()
        listening = nil
        state = .off
        (hearing, sentence, used) = ("", "", 0)
    }

    // MARK: Understanding

    /// The text grows while someone speaks, and is corrected on the way. Acting on it early once made a set called "Li",
    /// on the way to "lipstick". So a command counts once the Mac says that the sentence is over, about a second after it.
    func hear(_ text: String, _ isFinal: Bool) {
        // The Mac's own voice is not a command.
        guard model?.onSet.isSpeaking != true else { return }
        sentence = text
        let order = order(in: fresh), shown = order ?? ""
        if hearing != shown { hearing = shown }
        pausing?.cancel()
        if isFinal {
            obey(order)
            (sentence, used) = ("", 0)
        } else if let order, !order.isEmpty {
            // In a noisy room the end may not be noticed. While someone speaks, new words come at least once a second.
            pausing = Task {
                try? await Task.sleep(for: .milliseconds(2500))
                if !Task.isCancelled { obey(order) }
            }
        }
    }

    private var fresh: String { sentence.split(whereSeparator: \.isWhitespace).dropFirst(used).joined(separator: " ") }

    /// Nil if the words were not meant for the camera.
    private func order(in text: String) -> String? {
        guard choices.needsName else { return text }
        if let order = SpokenCommand.order(in: text, after: choices.ownName) {
            if order.isEmpty { awakeUntil = .now + .seconds(6) }
            return order
        }
        return ContinuousClock.now < awakeUntil ? text : nil
    }

    private func obey(_ order: String?) {
        guard let order, !order.isEmpty else { return }
        used = sentence.split(whereSeparator: \.isWhitespace).count
        hearing = ""
        guard let commands = SpokenCommand.read(order, isAddressed: choices.needsName) else {
            // Without the name, everything that is no command is just talk.
            if choices.needsName, SpokenCommand.order(in: sentence, after: choices.ownName) != nil {
                // "The camera is over there" was meant for someone else, so a long sentence is no reason for a sound.
                reply("\u{201C}\(order)\u{201D} is not a command", isDone: false, isHeard: order.split(separator: " ").count <= 4)
            }
            return
        }
        // "Two stops down." And after a breath: "Mark that one."
        awakeUntil = .now + .seconds(4)
        var done: [String] = []
        for command in commands {
            switch model?.obey(command, choices) {
            case .done(let words)?: done.append(words)
            case .refused(let words)?: return reply((done + [words]).joined(separator: ". "), isDone: false)
            case nil: return
            }
        }
        reply(done.joined(separator: ", "), isDone: true)
    }

    private func reply(_ words: String, isDone: Bool, isHeard: Bool = true) {
        answer = (words, isDone)
        // What was only talk is not kept anywhere.
        if isDone { model?.log.add(.event, "By voice: \(words)") }
        switch isHeard ? choices.answer : .none {
        case .none: break
        case .sound: NSSound(named: isDone ? "Tink" : "Funk")?.play()
        case .voice: model?.onSet.say(words)
        }
        forgetting?.cancel()
        forgetting = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { answer = nil }
        }
    }
}

// MARK: Carrying out

enum SpokenResult { case done(String), refused(String) }

extension ShootingModel {
    /// The photos on screen, in the library or beside the live view.
    private var shownDesk: PhotoDesk { library.isOpen ? library.desk : desk }

    func obey(_ command: SpokenCommand, _ choices: VoiceControl.Choices) -> SpokenResult {
        switch command {
        case .shoot:
            guard isConnected else { return .refused("No camera") }
            pressShutter()
        case .focus:
            guard isConnected, hasFrame else { return .refused("No live view") }
            focus.focusAgain()
        case .nextSet(let name):
            guard let shoot = shoots.current else { return .refused("Start a shoot first") }
            let new = name ?? NextSet.name(after: shoot.setTitle, existing: shoots.sets())
            shoots.start(set: new)
            return .done("Set \u{201C}\(new)\u{201D}")
        case .stops(let named, let stops): return turn(named, by: stops, choices)
        case .change(let setting, let text): return dial(setting, to: text)
        case .act(let action): return act(action)
        case .latest:
            guard !desk.items.isEmpty else { return .refused("No photos yet") }
            library.isOpen = false
            desk.show(at: 0)
        case .undo:
            guard marks.undo?.canUndo == true else { return .refused("Nothing to undo") }
            let name = marks.undo?.undoActionName ?? ""
            marks.undo?.undo()
            return .done(name.isEmpty ? "Undone" : "Undone: \(name)")
        case .makeReference: return onSet.useShown() ? .done("\(OnSet.number(onSet.reference?.name ?? "")) is the reference") : .refused("No photos yet")
        case .findFlaws:
            guard !desk.items.isEmpty else { return .refused("No photos yet") }
            onSet.findFlaws()
            return .done("Looking for flaws")
        case .showLiveView:
            library.isOpen = false
            desk.close()
        case .showPhotos: library.isOpen = true
        case .stopListening: voice.stop()
        }
        return .done(command.words)
    }

    private func turn(_ named: CameraSetting?, by stops: Double, _ choices: VoiceControl.Choices) -> SpokenResult {
        guard isConnected else { return .refused("No camera") }
        let canCompensate = !camera.isManual && camera.choices[.exposureCompensation]?.isEmpty == false
        let setting = named ?? (canCompensate ? .exposureCompensation : choices.stops)
        guard let values = camera.choices[setting], !values.isEmpty else { return .refused("The camera sets the \(setting.title.lowercased()) itself now") }
        guard let now = value(of: setting), let amount = now.amount else { return .refused("\(setting.title) is on \(value(of: setting)?.name ?? "Auto")") }
        let wanted: Double = switch setting {
        case .aperture: amount * pow(2, -stops / 2)
        case .exposureCompensation: amount + stops
        default: amount * pow(2, stops)
        }
        guard let target = values.filter({ $0.amount != nil }).closest(to: SettingValue("", amount: wanted), in: setting), target != now else {
            return .refused("\(setting.title) goes no further than \(now.name)")
        }
        set(setting, to: target)
        return .done("\(setting.title) \(target.name)")
    }

    private func dial(_ setting: CameraSetting, to text: String) -> SpokenResult {
        guard isConnected else { return .refused("No camera") }
        if setting == .kelvin, value(of: .whiteBalance)?.name != "Kelvin", let kelvin = camera.choices[.whiteBalance]?.first(where: { $0.name == "Kelvin" }) { set(.whiteBalance, to: kelvin) }
        guard let values = camera.choices[setting], let value = values.typed(text, in: setting) else { return .refused("The camera has no \(setting.title.lowercased()) \(text) now") }
        set(setting, to: value)
        return .done("\(setting.title) \(value.name)")
    }

    /// Marks go to the photo on show, or else to the newest, which stays in the filmstrip so that the live view goes on.
    private func act(_ action: MarkAction) -> SpokenResult {
        let desk = shownDesk
        if desk.current != nil {
            desk.run(action)
            return .done(action.title)
        }
        guard let newest = desk.items.first else { return .refused("No photos yet") }
        guard action.marks else {
            desk.show(at: 0)
            if !action.moves { desk.run(action) }
            return .done(action.title)
        }
        // Said twice, it is meant twice. A button takes the mark away then.
        let new = MarkButton.run([action], on: marks[newest.id]).marks
        guard marks.set([newest.id: new], name: action.title) else { return .refused("The mark was not saved") }
        return .done("\(OnSet.number(newest.name)): \(action.title)")
    }
}

// MARK: The microphone

/// Turns what the microphone hears into words, with the Mac's own speech recognition.
@available(macOS 26, *)
@MainActor
private final class Ear {
    enum Fault: LocalizedError {
        case language, noMicrophone

        var errorDescription: String? {
            switch self {
            case .language: "This Mac has no speech recognition for English yet."
            case .noMicrophone: "No microphone was found."
            }
        }
    }

    private let names: [String]
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?

    init(names: [String]) { self.names = names }

    func listen() async throws -> AsyncThrowingStream<(String, Bool), any Error> {
        // The commands are English, whatever language the Mac speaks.
        let wanted = Locale.current.language.languageCode?.identifier == "en" ? Locale.current : Locale(identifier: "en-US")
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) else { throw Fault.language }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        // Nothing to fetch on most Macs. Otherwise Apple's language file comes once, and then works without a network.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) { try await request.downloadAndInstall() }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw Fault.language }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings[.general] = names + ["stops down", "stops up", "ISO", "aperture", "f 8", "shutter", "next set", "reject", "kelvin", "reference"]
        try? await analyzer.setContext(context)
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        (self.analyzer, self.input) = (analyzer, input)
        try open(format, input)
        try await analyzer.start(inputSequence: stream)
        return AsyncThrowingStream { words in
            let reading = Task {
                do {
                    for try await result in transcriber.results { words.yield((String(result.text.characters), result.isFinal)) }
                    words.finish()
                } catch {
                    words.finish(throwing: error)
                }
            }
            words.onTermination = { _ in reading.cancel() }
        }
    }

    private func open(_ format: AVAudioFormat, _ input: AsyncStream<AnalyzerInput>.Continuation) throws {
        let node = engine.inputNode, own = node.outputFormat(forBus: 0)
        guard own.sampleRate > 0, own.channelCount > 0, let converter = AVAudioConverter(from: own, to: format) else { throw Fault.noMicrophone }
        Self.tap(node, own, converter, format, input)
        engine.prepare()
        try engine.start()
    }

    /// Runs on the sound system's own thread, so it touches nothing of this class.
    private nonisolated static func tap(_ node: AVAudioInputNode, _ own: AVAudioFormat, _ converter: AVAudioConverter, _ format: AVAudioFormat,
                                        _ input: AsyncStream<AnalyzerInput>.Continuation) {
        node.installTap(onBus: 0, bufferSize: 4096, format: own) { buffer, _ in
            let room = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / own.sampleRate).rounded(.up)) + 32
            guard let target = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
            var isGiven = false
            converter.convert(to: target, error: nil) { _, status in
                status.pointee = isGiven ? .noDataNow : .haveData
                defer { isGiven = true }
                return isGiven ? nil : buffer
            }
            if target.frameLength > 0 { input.yield(AnalyzerInput(buffer: target)) }
        }
    }

    func stop() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        input?.finish()
        await analyzer?.cancelAndFinishNow()
        (analyzer, input) = (nil, nil)
    }
}
