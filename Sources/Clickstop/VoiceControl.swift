import AppKit
import Assist
import AVFoundation
import Cameras
import Combine
import Shoots
import Words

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
            (conversation.name, conversation.needsName) = (choices.ownName, choices.needsName)
            if choices.answer != oldValue.answer { speaker.stop() }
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

    let speaker = Speaker()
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
    /// Tells orders from talk, and from the Mac's own voice.
    private var conversation = Conversation(name: SpokenCommand.usualName, needsName: true)
    private var clock = SoundClock()
    /// What is being carried out. The next order waits for it.
    private var work: Task<Void, Never>?
    /// What the last sentence turned on the camera, and what it was before. For "undo that".
    private(set) var lastTurned: [CameraSetting: SettingValue] = [:]
    private var waiting: [Sentence] = []

    private struct Sentence {
        var commands: [SpokenCommand]
        var unclear: [String]
    }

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
        /// Says that a sentence is over. By itself the speech recognition may wait six seconds for more.
        let finish: @Sendable () -> Void
    }

    init() {
        choices = Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Choices.self, from: $0) } ?? Choices()
        speaker.onChange = { [weak self] in self?.spoke($0) }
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
        guard !isOn, model?.purchases.allows() != false else { return }
        guard #available(macOS 26, *) else { return state = .failed(loc("Voice control needs macOS 26 or later.")) }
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
                (clock, conversation) = (SoundClock(), Conversation(name: choices.ownName, needsName: choices.needsName))
                try connect()
                state = .listening
                watch()
                for try await (words, isFinal) in words where run == mine { hear(words, isFinal) }
                if run == mine { fail(VoiceFault.ended) }
            } catch {
                if run == mine { fail(error) }
            }
            await reader.close()
        }
    }

    func stop() {
        guard state != .off else { return }
        interrupt()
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
        (hearing, talk, isWaiting) = ("", "", false)
        halt()
    }

    /// The Escape key, or "stop". False if nothing was being said or carried out.
    @discardableResult
    func interrupt() -> Bool {
        guard speaker.isSpeaking || isBusy || !aloud.done.isEmpty || !aloud.problems.isEmpty else { return false }
        halt()
        return true
    }

    private func halt() {
        speaking?.cancel()
        aloud = ([], [])
        speaker.stop()
        waiting = []
        work?.cancel()
        // What was carried out already stays.
        work = nil
        conversation.isBusy = false
    }

    private var isBusy: Bool { work != nil }

    /// - Parameter before: Empty if the last thing was something else.
    func turned(_ before: [CameraSetting: SettingValue]) { lastTurned = before }

    /// The microphone hears it as well, so it must be known when the Mac speaks.
    private func spoke(_ words: String?) { if let words { conversation.speaks(words, at: clock.now) } else { conversation.isSilent(at: clock.now) } }

    // MARK: The microphone

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Listens to the chosen microphone. The speech recognition goes on when it changes.
    private func connect() throws {
        guard let speech else { return }
        source?.stop()
        source = nil
        guard let best = microphones.best(for: choices.microphone) else { throw VoiceFault.noMicrophone }
        connection += 1
        let mine = connection, gauge = SoundGauge(), clock = clock
        let pass: @Sendable (SoundMoment) -> Void = { [weak self] moment in
            speech.write(moment)
            clock.add(moment)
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
        finishSentence()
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
            if isGone { tell(loc("\u{201C}\(old)\u{201D} is gone. Listening to \u{201C}\(best.name)\u{201D}"), isHeard: true) }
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
        let name = microphone.map { "\u{201C}\($0.name)\u{201D}" } ?? loc("The microphone")
        return switch trouble {
        case .nothing: loc("No sound comes from \(name)")
        case .silence: loc("\(name) is silent. It may be muted or turned down")
        case .noWords: loc("Sound comes from \(name), but no words. Speak closer to it")
        case nil: ""
        }
    }

    // MARK: Understanding

    /// Whether words came that were meant for the app, and the end of their sentence is still to come.
    private var isWaiting = false

    /// Whether the orders of the text so far were looked at in this pause.
    private var isRead = false

    /// As soon as the voice pauses and the text has caught up with it, the orders in it are carried out, while the speech
    /// recognition goes on listening. It is told to finish only if something is still unclear long after the voice: what
    /// someone says right after that comes back as nonsense, and "ISO 400" was lost behind a breath.
    private func finishSentence() {
        guard isWaiting, let pause = ears.pause else { return }
        if pause > 0.8, !isRead, let end = conversation.end, end > clock.now - pause - 0.3 {
            isRead = true
            let result = conversation.breathes()
            obey(result)
            isWaiting = result.isWaiting
        }
        guard isWaiting, pause > 1.5 else { return }
        isWaiting = false
        speech?.finish()
    }

    /// The text grows while someone speaks, and is corrected on the way. Acting on it early once made a set called "Li",
    /// on the way to "lipstick". So a command waits until the voice pauses, and a name until the sentence is over.
    /// Only "stop" does not wait.
    func hear(_ words: [HeardWord], _ isFinal: Bool) {
        let text = words.map(\.text).joined(separator: " ")
        if text.contains(where: \.isLetter) {
            ears.understood()
            trouble = nil
        }
        conversation.isBusy = isBusy || speaker.isSpeaking
        let result = conversation.hear(words, isFinal: isFinal)
        if talk != text, !text.isEmpty, !speaker.isSpeaking { talk = text }
        if hearing != result.shown { hearing = result.shown }
        pausing?.cancel()
        (isWaiting, isRead) = (!isFinal && result.isWaiting, false)
        obey(result)
        if isFinal {
            count.all += 1
            if result.isMeant { count.meant += 1 }
            // Said without the name, and it would have been a command: the one thing nobody can guess.
            if result.lacksName, !isKnown { tell(loc("Say \u{201C}\(choices.ownName)\u{201D} first: \u{201C}\(choices.ownName), \(text.prefix(1).lowercased() + text.dropFirst())\u{201D}")) }
            hearing = ""
            forget()
        } else if result.isWaiting {
            finishSentence()
            // In a noisy room the pause may not be noticed. While someone speaks, new words come at least once a second.
            pausing = Task {
                try? await Task.sleep(for: .milliseconds(2300))
                guard !Task.isCancelled else { return }
                if isWaiting { speech?.finish() }
                isWaiting = false
                try? await Task.sleep(for: .milliseconds(1200))
                if !Task.isCancelled { obey(conversation.pauses()) }
            }
        }
    }

    private func obey(_ result: Conversation.Result) {
        if let stop = result.commands.first, stop.isStop { return obey(stop: stop) }
        guard !result.commands.isEmpty || result.isNamed && !result.unclear.isEmpty else { return }
        carryOut(Sentence(commands: result.commands, unclear: result.unclear))
    }

    /// Also when it was typed.
    func obey(stop: SpokenCommand) {
        hearing = ""
        interrupt()
        switch stop {
        case .stopListening: return self.stop()
        case .beQuiet:
            choices.answer = .none
            // Whatever else speaks to the photographer is quiet from now on, too.
            if model?.onSet.choices.signal == .voice { model?.onSet.choices.signal = .none }
        default:
            // What "stop" ends on the camera, as the Escape key and the shutter button do.
            if model?.series.isRunning == true { model?.series.stop() } else if model?.camera.isRecording == true { model?.toggleMovie() }
        }
        (isKnown, count.done) = (true, count.done + 1)
        model?.log.add(.event, "By voice: \(stop.words)")
        // Whoever asks for silence does not want to hear that.
        tell(stop.words, isDone: true)
    }

    /// One order after the other, so that a photo is taken with the settings that were said before it.
    private func carryOut(_ sentence: Sentence) {
        waiting.append(sentence)
        guard work == nil else { return }
        hearing = ""
        work = Task {
            while !Task.isCancelled, let model, !waiting.isEmpty {
                let sentence = waiting.removeFirst()
                if sentence.commands.isEmpty {
                    notUnderstood(sentence.unclear.joined(separator: "\u{2026} "))
                    continue
                }
                let report = await VoiceOrders(model: model, voice: self).carryOut(sentence.commands)
                // "Stop" has said its own word.
                guard !Task.isCancelled else { return }
                self.report(report, sentence.unclear)
            }
            if !Task.isCancelled { work = nil }
        }
    }

    /// "The camera is over there" was meant for someone else, so a long sentence is no reason for a sound.
    private func notUnderstood(_ words: String) {
        model?.log.add(.event, "By voice: the name was heard, and then no command")
        tell(loc("\u{201C}\(words)\u{201D} is not a command"), isHeard: words.split(separator: " ").count <= 4)
    }

    /// Says once what came of it, in as few words as possible.
    private func report(_ report: VoiceReport, _ unclear: [String]) {
        let problems = report.problems + unclear.map { loc("I did not understand \u{201C}\($0)\u{201D}") }
        if !report.done.isEmpty { (isKnown, count.done) = (true, count.done + 1) }
        if !report.done.isEmpty { model?.log.add(.event, "By voice: \(report.done.joined(separator: ", "))") }
        // What was only talk is not kept anywhere.
        for problem in report.problems { model?.log.add(.event, "By voice, not done: \(problem)") }
        answer = (([report.done.joined(separator: ", ")].filter { !$0.isEmpty } + problems).joined(separator: ". "), problems.isEmpty)
        forget()
        switch choices.answer {
        case .none: break
        case .sound: if !problems.isEmpty { speaker.play("Funk") } else if !report.isObvious { speaker.play("Tink") }
        case .voice:
            aloud.done += report.isObvious ? [] : report.spoken
            aloud.problems += problems
            speakUp()
        }
    }

    /// What is still to be said aloud.
    private var aloud = (done: [String](), problems: [String]())
    private var speaking: Task<Void, Never>?

    /// One answer to everything that was said, once the photographer is done. While two voices speak at once, the Mac
    /// understands neither, so it waits longer than for a breath, and speaks for two seconds at most. Everything is on screen, too.
    private func speakUp() {
        speaking?.cancel()
        guard !aloud.done.isEmpty || !aloud.problems.isEmpty else { return }
        speaking = Task {
            for _ in 0..<60 where !Task.isCancelled && (isBusy || (ears.pause ?? 9) < 2.4) { try? await Task.sleep(for: .milliseconds(100)) }
            guard !Task.isCancelled else { return }
            let (done, problems) = aloud
            aloud = ([], [])
            guard !isBusy, (ears.pause ?? 9) >= 2.4 else { return }
            let isLong = done.count > 2 || !problems.isEmpty && !done.isEmpty
            speaker.say((problems.prefix(1) + (!isLong ? done : problems.isEmpty ? [loc("All done")] : [loc("The rest is done")])).joined(separator: ". "))
        }
    }

    /// Shows a word that needs no voice.
    private func tell(_ words: String, isDone: Bool = false, isHeard: Bool = false) {
        answer = (words, isDone)
        if isHeard, choices.answer != .none { speaker.play("Funk") }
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

/// How many seconds of sound the speech recognition was given. It tells the time of each word on this clock.
final class SoundClock: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds = 0.0

    var now: Double { lock.withLock { seconds } }

    func add(_ moment: SoundMoment) {
        let length = Double(moment.sound.frameLength) / moment.sound.format.sampleRate
        lock.withLock { seconds += length }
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
