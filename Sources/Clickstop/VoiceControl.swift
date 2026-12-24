import AppKit
import Assist
import AVFoundation
import Cameras
import Combine
import Shoots
import Speech

/// Listens for commands, for hands that hold a reflector or a sauce bottle. The words are understood on this Mac,
/// and neither the sound nor the words are kept.
@MainActor
final class VoiceControl: ObservableObject {
    enum State: Equatable {
        case off, starting
        /// Apple's speech file comes from the network once. How much of it is here, from 0 to 1.
        case fetching(Double)
        case listening
        case failed(String)
    }

    struct Choices: Codable, Equatable {
        enum Answer: String, Codable, CaseIterable { case none = "Nothing", sound = "A Sound", voice = "The Mac Says It" }

        /// Nil follows System Settings.
        var microphone: Microphone?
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
    @Published var choices: Choices {
        didSet {
            guard choices != oldValue else { return }
            if let data = try? JSONEncoder().encode(choices) { Storage.defaults.set(data, forKey: Self.key) }
            if choices.microphone != oldValue.microphone { follow() }
        }
    }
    /// What is being said, once it is meant for the camera.
    @Published private(set) var hearing = ""
    /// The last words, whoever they were meant for, to see that it hears at all.
    @Published private(set) var talk = ""
    /// What the last command did, or why nothing happened. It fades after a while.
    @Published private(set) var answer: (words: String, isDone: Bool)?
    /// The one it listens to.
    @Published private(set) var microphone: Microphone?
    /// Why nothing happens when someone speaks.
    @Published private(set) var trouble: Hearing.Trouble?
    /// Until the first command worked, everything that is heard is shown.
    @Published private(set) var isKnown = false

    let microphones = Microphones()
    let meter = SoundMeter()
    weak var model: ShootingModel?

    private static let key = "voice"
    private var listening: Task<Void, Never>?
    private var watching: Task<Void, Never>?
    private var pausing: Task<Void, Never>?
    private var forgetting: Task<Void, Never>?
    private var following: AnyCancellable?
    /// Turning it off and on again quickly must not end the new one.
    private var run = 0
    /// How much of the sentence that is being said was carried out already.
    private var used = 0
    private var sentence = ""
    /// Until then the name is not needed: someone said only the name, or goes on after a command.
    private var awakeUntil = ContinuousClock.now

    /// Where the sound goes, once the speech recognition is ready.
    private var speech: Speech?
    private var source: (any SoundSource)?
    private var connection = 0
    private var ears = Hearing(at: 0)
    private var connected = 0.0
    private var kind = ""
    private var didTryAgain = false
    /// For the log: how many sentences were heard, and how many of them began with the name.
    private var count = (all: 0, meant: 0, done: 0)

    struct Speech: Sendable {
        let format: AVAudioFormat
        let write: @Sendable (SoundMoment) -> Void
    }

    init() {
        choices = Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Choices.self, from: $0) } ?? Choices()
        following = microphones.looked.sink { [weak self] in MainActor.assumeIsolated { self?.follow() } }
    }

    var isOn: Bool {
        switch state {
        case .off, .failed: false
        case .starting, .fetching, .listening: true
        }
    }
    static var isAvailable: Bool { if #available(macOS 26, *) { true } else { false } }
    /// Only System Settings can change that.
    static var isForbidden: Bool { [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio)) && DemoVoice.shared == nil }

    func toggle() { isOn ? stop() : start() }

    func start() {
        guard !isOn else { return }
        guard #available(macOS 26, *) else { return state = .failed("Voice control needs macOS 26 or later.") }
        state = .starting
        (answer, count) = (nil, (0, 0, 0))
        run += 1
        let mine = run
        listening = Task {
            // Not asked in a try-out with a simulated microphone.
            if DemoVoice.shared == nil, await !AVCaptureDevice.requestAccess(for: .audio) { return fail(VoiceFault.forbidden) }
            await microphones.look()
            let reader = SpeechReader(names: [choices.ownName])
            do {
                let (speech, words) = try await reader.open { share in if self.run == mine { self.state = .fetching(share) } }
                guard run == mine, !Task.isCancelled else { return await reader.close() }
                self.speech = speech
                didTryAgain = false
                try connect()
                state = .listening
                watch()
                for try await (text, isFinal) in words where run == mine { hear(text, isFinal) }
                if run == mine { fail(VoiceFault.ended) }
            } catch {
                if run == mine { fail(error) }
            }
            await reader.close()
        }
    }

    func stop() {
        guard state != .off else { return }
        if state == .listening { model?.log.add(.event, "Voice control off. Sentences heard: \(count.all), for the camera: \(count.meant), carried out: \(count.done)") }
        end()
        state = .off
    }

    private func fail(_ error: any Error) {
        end()
        state = .failed(error.localizedDescription)
        model?.log.add(.problem, "Voice control stopped: \(error.localizedDescription)")
    }

    private func end() {
        run += 1
        for task in [listening, watching, pausing] { task?.cancel() }
        (listening, watching, pausing) = (nil, nil, nil)
        source?.stop()
        (source, speech, microphone, trouble) = (nil, nil, nil, nil)
        connection += 1
        meter.show(0)
        (hearing, talk, sentence, used) = ("", "", "", 0)
    }

    // MARK: The microphone

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Listens to the chosen microphone. The speech recognition goes on when it changes.
    private func connect() throws {
        guard let speech else { return }
        source?.stop()
        source = nil
        guard let best = microphones.best(for: choices.microphone) else { throw VoiceFault.noMicrophone }
        connection += 1
        let mine = connection, gauge = SoundGauge()
        let pass: @Sendable (SoundMoment) -> Void = { [weak self] moment in
            speech.write(moment)
            guard let (loudness, length) = gauge.add(moment) else { return }
            let kind = moment.kind
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.measure(loudness, length, kind, mine) } }
        }
        let source: any SoundSource = if let demo = DemoVoice.shared { try DemoSource(demo, format: speech.format, hear: pass) } else {
            try MicrophoneSource(best, format: speech.format, hear: pass)
        }
        self.source = source
        (microphone, trouble, kind, connected) = (best, nil, "", Self.now)
        ears = Hearing(at: connected, patience: best.isBluetooth == true ? 8 : 3)
        try source.start()
    }

    private func measure(_ loudness: Loudness, _ length: Double, _ kind: String, _ from: Int) {
        guard from == connection else { return }
        if self.kind.isEmpty { model?.log.add(.event, "Voice control listens to \(microphone?.name ?? "a microphone") (\(kind))") }
        self.kind = kind
        ears.heard(loudness, for: length, at: Self.now)
        meter.show(loudness.meter)
    }

    /// Looks twice a second whether sound and words still come.
    private func watch() {
        watching = Task {
            var looked = Self.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, state == .listening else { return }
                // If the app itself was held up, the sound of that time is still on its way here.
                let isLate = Self.now - looked > 1.5
                looked = Self.now
                if isLate { continue }
                if !didTryAgain, ears.isBroken(at: Self.now) {
                    again()
                    continue
                }
                let found = ears.trouble(at: Self.now)
                if found == nil, Self.now - connected > 20 { didTryAgain = false }
                if found == .nothing {
                    meter.show(0)
                    if !didTryAgain {
                        again()
                        continue
                    }
                }
                guard found != trouble else { continue }
                trouble = found
                if found != nil { model?.log.add(.problem, "Voice control: \(troubleWords) (\(kind.isEmpty ? "no sound yet" : kind), loudest \(Int(ears.loudest)) dB)") }
            }
        }
    }

    /// Another microphone was chosen, plugged in or taken away.
    private func follow() {
        guard state == .listening, let best = microphones.best(for: choices.microphone) else {
            if state == .listening { fail(VoiceFault.noMicrophone) }
            return
        }
        guard best.id != microphone?.id || source?.isThere == false else { return }
        let isGone = microphone.map { old in !microphones.all.contains { $0.id == old.id } } ?? false, old = microphone?.name ?? ""
        do {
            didTryAgain = false
            try connect()
            if isGone { reply("\u{201C}\(old)\u{201D} is gone. Listening to \u{201C}\(best.name)\u{201D}", isDone: false) }
        } catch { fail(error) }
    }

    /// The sound stopped. Once, that may be a hiccup.
    private func again() {
        model?.log.add(.problem, "Voice control: no sound from \(microphone?.name ?? "the microphone"), so it connects again")
        didTryAgain = true
        do { try connect() } catch { fail(error) }
    }

    /// What is wrong, and what to do about it.
    var troubleWords: String {
        let name = microphone.map { "\u{201C}\($0.name)\u{201D}" } ?? "The microphone"
        return switch trouble {
        case .nothing: "No sound comes from \(name)"
        case .silence: "\(name) is silent. It may be muted or turned down"
        case .noWords: "Sound comes from \(name), but no words. Speak closer to it"
        case nil: ""
        }
    }

    // MARK: Understanding

    /// The text grows while someone speaks, and is corrected on the way. Acting on it early once made a set called "Li",
    /// on the way to "lipstick". So a command counts once the Mac says that the sentence is over, about a second after it.
    func hear(_ text: String, _ isFinal: Bool) {
        if text.contains(where: \.isLetter) {
            ears.understood()
            trouble = nil
        }
        // The Mac's own voice is not a command.
        guard model?.onSet.isSpeaking != true else { return }
        sentence = text
        if talk != text, !text.isEmpty { talk = text }
        let orders = orders(in: fresh), shown = (orders ?? []).filter { !$0.isEmpty }.joined(separator: ", ")
        if hearing != shown { hearing = shown }
        pausing?.cancel()
        if isFinal {
            count.all += 1
            if orders != nil { count.meant += 1 }
            obey(orders)
            // Said without the name, and it would have been a command: the one thing nobody can guess.
            if orders == nil, !isKnown, SpokenCommand.read(text) != nil {
                reply("Say \u{201C}\(choices.ownName)\u{201D} first: \u{201C}\(choices.ownName), \(text.prefix(1).lowercased() + text.dropFirst())\u{201D}", isDone: false, isHeard: false)
            }
            (sentence, used) = ("", 0)
            forget()
        } else if let orders, orders.last?.isEmpty == false {
            // In a noisy room the end may not be noticed. While someone speaks, new words come at least once a second.
            pausing = Task {
                try? await Task.sleep(for: .milliseconds(2500))
                if !Task.isCancelled { obey(orders) }
            }
        }
    }

    private var fresh: String { sentence.split(whereSeparator: \.isWhitespace).dropFirst(used).joined(separator: " ") }

    /// Nil if the words were not meant for the camera.
    private func orders(in text: String) -> [String]? {
        guard choices.needsName else { return [text] }
        if let orders = SpokenCommand.orders(in: text, after: choices.ownName) {
            if orders.last?.isEmpty == true { awakeUntil = .now + .seconds(6) }
            return orders
        }
        return ContinuousClock.now < awakeUntil ? [text] : nil
    }

    private func obey(_ orders: [String]?) {
        let orders = (orders ?? []).filter { !$0.isEmpty }
        guard let last = orders.last else { return }
        used = sentence.split(whereSeparator: \.isWhitespace).count
        hearing = ""
        let commands = orders.flatMap { SpokenCommand.read($0, isAddressed: choices.needsName) ?? [] }
        // Only the last one can be something else. What came before it still counts.
        let isClear = SpokenCommand.read(last, isAddressed: choices.needsName) != nil, unclear = "\u{201C}\(last)\u{201D} is not a command"
        guard !commands.isEmpty else {
            // Without the name, everything that is no command is just talk.
            if choices.needsName, SpokenCommand.orders(in: sentence, after: choices.ownName) != nil {
                // "The camera is over there" was meant for someone else, so a long sentence is no reason for a sound.
                reply(unclear, isDone: false, isHeard: last.split(separator: " ").count <= 4)
                model?.log.add(.event, "By voice: the name was heard, and then no command")
            }
            return
        }
        // "Two stops down." And after a breath: "Mark that one."
        awakeUntil = .now + .seconds(4)
        var done: [String] = []
        for command in commands {
            switch model?.obey(command, choices) {
            case .done(let words)?: done.append(words)
            case .refused(let words)?:
                model?.log.add(.event, "By voice, not done: \(words)")
                return reply((done + [words]).joined(separator: ". "), isDone: false)
            case nil: return
            }
        }
        (isKnown, count.done) = (true, count.done + 1)
        if isClear { return reply(done.joined(separator: ", "), isDone: true) }
        model?.log.add(.event, "By voice: \(done.joined(separator: ", "))")
        reply((done + [unclear]).joined(separator: ". "), isDone: false)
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
        forget()
    }

    private func forget() {
        forgetting?.cancel()
        forgetting = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { (answer, talk) = (nil, "") }
        }
    }
}

/// How loud it is, apart from everything else, as it changes many times a second.
@MainActor
final class SoundMeter: ObservableObject {
    @Published private(set) var level = 0.0

    /// Up at once and down slowly, so that the eye can follow.
    func show(_ new: Double) {
        let next = new == 0 ? 0 : max(new, level * 0.8)
        if abs(next - level) > 0.01 || next == 0 && level != 0 { level = next }
    }
}

/// Puts moments of sound together until it is worth telling the screen, about fourteen times a second. Used on the queue of the sound only.
private final class SoundGauge: @unchecked Sendable {
    private var loudness = Loudness(middle: 0, peak: 0)
    private var length = 0.0

    func add(_ moment: SoundMoment) -> (Loudness, Double)? {
        loudness = Loudness(middle: max(loudness.middle, moment.loudness.middle), peak: max(loudness.peak, moment.loudness.peak))
        length += moment.length
        guard length >= 0.07 else { return nil }
        defer { (loudness, length) = (Loudness(middle: 0, peak: 0), 0) }
        return (loudness, length)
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
        do {
            let (setting, target) = try brighter(named, by: stops, manually: choices.stops)
            set(setting, to: target)
            return .done("\(setting.title) \(target.name)")
        } catch {
            return .refused(error.localizedDescription)
        }
    }

    /// Finds the value that makes the photo brighter by so many stops, or darker below zero.
    /// - Parameters:
    ///   - named: nil takes the compensation, or `other` where everything is set by hand.
    func brighter(_ named: CameraSetting?, by stops: Double, manually other: CameraSetting) throws -> (setting: CameraSetting, value: SettingValue) {
        struct Refusal: LocalizedError { let errorDescription: String? }
        guard isConnected else { throw Refusal(errorDescription: "No camera") }
        let canCompensate = !camera.isManual && camera.choices[.exposureCompensation]?.isEmpty == false
        let setting = named ?? (canCompensate ? .exposureCompensation : other)
        guard let values = camera.choices[setting], !values.isEmpty else { throw Refusal(errorDescription: "The camera sets the \(setting.title.lowercased()) itself now") }
        guard let now = value(of: setting), let amount = now.amount else { throw Refusal(errorDescription: "\(setting.title) is on \(value(of: setting)?.name ?? "Auto")") }
        let wanted: Double = switch setting {
        case .aperture: amount * pow(2, -stops / 2)
        case .exposureCompensation: amount + stops
        default: amount * pow(2, stops)
        }
        guard let target = values.filter({ $0.amount != nil }).closest(to: SettingValue("", amount: wanted), in: setting), target != now else {
            throw Refusal(errorDescription: "\(setting.title) goes no further than \(now.name)")
        }
        return (setting, target)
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

// MARK: From sound to words

enum VoiceFault: LocalizedError {
    case forbidden, language, noMicrophone, busy(String), ended

    var errorDescription: String? {
        switch self {
        case .forbidden: "Clickstop may not use the microphone."
        case .language: "This Mac has no speech recognition for English yet."
        case .noMicrophone: "No microphone is connected."
        case .busy(let name): "\u{201C}\(name)\u{201D} cannot be used now."
        case .ended: "The speech recognition stopped."
        }
    }
}

/// Turns sound into words, with the Mac's own speech recognition.
@available(macOS 26, *)
@MainActor
private final class SpeechReader {
    private let names: [String]
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?

    init(names: [String]) { self.names = names }

    func open(fetching: @escaping @MainActor (Double) -> Void) async throws -> (VoiceControl.Speech, AsyncThrowingStream<(String, Bool), any Error>) {
        guard let locale = await Self.english() else { throw VoiceFault.language }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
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
        context.contextualStrings[.general] = names + ["stops down", "stops up", "ISO", "aperture", "f 8", "shutter", "next set", "reject", "kelvin", "reference"]
        try? await analyzer.setContext(context)
        // Otherwise the first sentence waits until everything is loaded.
        try await analyzer.prepareToAnalyze(in: format)
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        (self.analyzer, self.input) = (analyzer, input)
        try await analyzer.start(inputSequence: stream)
        let words = AsyncThrowingStream<(String, Bool), any Error> { words in
            let reading = Task {
                do {
                    // Every sentence after the first begins with a space.
                    for try await result in transcriber.results { words.yield((String(result.text.characters).trimmingCharacters(in: .whitespaces), result.isFinal)) }
                    words.finish()
                } catch {
                    words.finish(throwing: error)
                }
            }
            words.onTermination = { _ in reading.cancel() }
        }
        return (VoiceControl.Speech(format: format) { moment in if moment.sound.frameLength > 0 { input.yield(AnalyzerInput(buffer: moment.sound)) } }, words)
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
