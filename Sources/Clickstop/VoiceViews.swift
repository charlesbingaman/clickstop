import Assist
import Cameras
import Shortcuts
import SwiftUI

extension VoiceControl {
    /// Whether it cannot go on by itself.
    var needsHelp: Bool {
        if case .failed = state { return true }
        return trouble != nil
    }

    /// What stands below the name of the shoot while the microphone is on: what was just heard, what came of it, and why
    /// nothing happens. Nil once it is known to work and nobody speaks.
    func line(room: Int) -> String? {
        switch state {
        case .off: return nil
        case .starting: return "Turning on the microphone"
        case .fetching(let share): return "Getting speech file, \(Int(share * 100))%"
        case .failed(let reason): return Self.fit(reason, or: "Voice control is off", in: room)
        case .listening:
            if !hearing.isEmpty { return Self.quote(hearing, in: room) }
            if let answer { return Self.fit(answer.words, in: room) }
            if trouble != nil { return Self.fit(troubleWords, or: shortTrouble, in: room) }
            if isKnown { return nil }
            if !talk.isEmpty { return Self.quote(talk, in: room) }
            return Self.fit(choices.needsName ? "Say \u{201C}\(choices.ownName), next set\u{201D}" : "Say \u{201C}Next set\u{201D}", in: room)
        }
    }

    private var shortTrouble: String {
        switch trouble {
        case .nothing: "No sound comes in"
        case .silence: "Microphone is silent"
        case .noWords: "Speak closer to it"
        case nil: ""
        }
    }

    /// - Parameter short: What to say where the whole text has no room. Without it, the end is cut off.
    static func fit(_ text: String, or short: String? = nil, in room: Int) -> String {
        text.count <= room ? text : short ?? "\(text.prefix(room - 1))\u{2026}"
    }

    /// The end is the newest.
    static func quote(_ text: String, in room: Int) -> String {
        text.count <= room - 2 ? "\u{201C}\(text)\u{201D}" : "\u{201C}\u{2026}\(text.suffix(room - 3))\u{201D}"
    }
}

/// The name of the shoot, and below it the set and the next photo, or for a moment what the microphone heard.
struct ShootTitle: ViewModifier {
    @ObservedObject var voice: VoiceControl
    let title: String
    let subtitle: String
    let room: Int

    func body(content: Content) -> some View {
        content.navigationTitle(title).navigationSubtitle(voice.line(room: room) ?? subtitle)
    }
}

/// Moves with the sound, so that one sees at once whether the microphone hears anything.
struct SoundBars: View {
    @ObservedObject var meter: SoundMeter
    let count: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(meter.level * Double(count) > Double(index) + 0.3 ? Theme.ink : Theme.line.opacity(0.45)).frame(width: 3, height: 12)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(Int(meter.level * 100)) percent")
    }
}

/// Which microphone listens. In a menu it is a submenu.
struct MicrophonePicker: View {
    @ObservedObject var voice: VoiceControl
    @ObservedObject var microphones: Microphones

    /// By what macOS calls it, as names can change.
    private var choice: Binding<String?> {
        Binding(get: { voice.choices.microphone?.id }, set: { id in voice.choices.microphone = microphones.all.first { $0.id == id } })
    }

    var body: some View {
        Picker("Microphone", selection: choice) {
            Text(microphones.usual.map { "System Default (\($0.name))" } ?? "System Default").tag(String?.none)
            Divider()
            ForEach(microphones.all) { Text($0.name).tag(String?.some($0.id)) }
            if let chosen = voice.choices.microphone, !microphones.all.contains(where: { $0.id == chosen.id }) { Text("\(chosen.name) (not connected)").tag(String?.some(chosen.id)) }
        }
        .disabled(!VoiceControl.isAvailable)
    }
}

/// How it says what it did. The words below the name of the shoot are there in any case.
struct AnswerPicker: View {
    @ObservedObject var voice: VoiceControl
    let title: String

    var body: some View {
        Picker(title, selection: $voice.choices.answer) { ForEach(VoiceControl.Choices.Answer.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            .help("Once for each sentence. Photos and changes on screen speak for themselves.")
    }
}

enum SystemPlace: String {
    case sound = "com.apple.Sound-Settings.extension"
    case privacy = "com.apple.preference.security?Privacy_Microphone"

    @MainActor func open() { if let place = URL(string: "x-apple.systempreferences:\(rawValue)") { NSWorkspace.shared.open(place) } }
}

/// Voice control in the panel: on or off, which microphone, and whether it hears and understands.
struct VoiceSection: View {
    @ObservedObject var voice: VoiceControl

    @ViewState private var showsPhrases = ProcessInfo.processInfo.environment["LOOK_PHRASES"] != nil

    var body: some View {
        Section {
            Toggle("Voice control", isOn: Binding(get: { voice.isOn }, set: { $0 ? voice.start() : voice.stop() })).disabled(!VoiceControl.isAvailable)
            if case .failed(let reason) = voice.state { failure(reason) }
            MicrophonePicker(voice: voice, microphones: voice.microphones)
            if voice.isOn {
                check
                options
            }
            DisclosureGroup("What you can say", isExpanded: $showsPhrases) { PhraseList(name: voice.choices.needsName ? voice.choices.ownName : nil) }
        } footer: {
            Text("Everything here happens on this Mac. Sound is not kept, and no photo is ever marked or changed for you.").formFooter()
        }
    }

    private func failure(_ reason: String) -> some View {
        LabeledContent {
            if VoiceControl.isForbidden { Button("Open System Settings", action: SystemPlace.privacy.open) }
        } label: {
            Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert)
        }
    }

    // MARK: Does it hear me?

    @ViewBuilder private var check: some View {
        LabeledContent {
            SoundBars(meter: voice.meter, count: 24)
        } label: {
            Text("Level")
            if voice.microphone?.isBluetooth == true { Text("Headphones play in call quality while their microphone is on.") }
        }
        LabeledContent("Heard") {
            Text(heard).foregroundStyle(voice.trouble == nil ? AnyShapeStyle(Theme.soft) : AnyShapeStyle(Theme.alert))
                .lineLimit(2, reservesSpace: true).truncationMode(.head).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        if voice.trouble != nil {
            HStack(spacing: 8) {
                Button("Sound Settings\u{2026}", action: SystemPlace.sound.open)
                Button("Microphone Privacy\u{2026}", action: SystemPlace.privacy.open)
            }
        }
    }

    private var heard: String {
        switch voice.state {
        case .listening:
            if voice.trouble != nil { return voice.troubleWords }
            guard !voice.talk.isEmpty else { return voice.answer?.words ?? "Say something" }
            let quote = "\u{201C}\(voice.talk)\u{201D}"
            return voice.answer.map { "\(quote)\n\($0.words)" } ?? quote
        case .fetching(let share): return "Getting Apple\u{2019}s speech file, \(Int(share * 100))%"
        default: return "Turning on the microphone"
        }
    }

    // MARK: Options

    @ViewBuilder private var options: some View {
        Toggle(isOn: $voice.choices.needsName) {
            Text("Begin with \u{201C}\(voice.choices.ownName)\u{201D}")
            Text("Without it, talk on the set can set something off.")
        }
        if voice.choices.needsName {
            TextField("Name to listen for", text: $voice.choices.name, prompt: Text(SpokenCommand.usualName))
        }
        Picker("\u{201C}Two stops down\u{201D} changes", selection: $voice.choices.stops) {
            ForEach([CameraSetting.aperture, .shutterSpeed, .iso], id: \.self) { Text($0.title).tag($0) }
        }
        .help("In manual exposure. Otherwise it changes the exposure compensation.")
        AnswerPicker(voice: voice, title: "Answer with")
        LabeledContent {
            CommandKey(command: .voice)
        } label: {
            Text("To stop it")
            Text("Say \u{201C}Stop\u{201D} or press Esc. This key turns the microphone off at once.")
        }
    }
}
