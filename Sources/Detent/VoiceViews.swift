import Assist
import Cameras
import Shortcuts
import SwiftUI

/// The microphone is on, and what it heard. Always visible while it listens.
struct VoiceStatus: View {
    @ObservedObject var voice: VoiceControl

    var body: some View {
        HStack(spacing: 10) {
            words
            if voice.trouble != nil {
                Menu("Microphone") { MicrophoneChoices(voice: voice, microphones: voice.microphones) }.fixedSize().help("Choose another microphone")
            } else if VoiceControl.isForbidden, !voice.isOn {
                Button("Open System Settings", action: SystemPlace.privacy.open).fixedSize()
            }
            HStack(spacing: 0) {
                if voice.state == .listening { SoundBars(meter: voice.meter, count: 5).help(voice.microphone?.name ?? "") }
                Button(action: voice.toggle) {
                    Image(systemName: voice.isOn ? "microphone.fill" : "microphone.slash").foregroundStyle(voice.isOn ? Theme.ink : Theme.alert)
                        .frame(width: OnSetLine.height, height: OnSetLine.height).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tip(voice.isOn ? "Stop listening" : "Listen again", .voice)
                .accessibilityLabel(voice.isOn ? "Stop listening" : "Listen again")
            }
            .fixedSize()
        }
    }

    @ViewBuilder private var words: some View {
        switch voice.state {
        case .failed(let reason): Text(reason).foregroundStyle(Theme.alert).truncationMode(.tail).help(reason)
        case .off, .starting: Text("Turning on the microphone").foregroundStyle(Theme.soft)
        case .fetching(let share): Text("Getting Apple\u{2019}s speech file, \(Int(share * 100))%").monospacedDigit().foregroundStyle(Theme.soft)
        case .listening:
            if !voice.hearing.isEmpty {
                quote(voice.hearing)
            } else if let answer = voice.answer {
                Text(answer.words).foregroundStyle(answer.isDone ? Theme.ink : Theme.alert).truncationMode(.tail).help(answer.words)
            } else if voice.trouble != nil {
                Text(voice.troubleWords).foregroundStyle(Theme.alert).truncationMode(.tail).help(voice.troubleWords)
            } else if !voice.isKnown, !voice.talk.isEmpty {
                quote(voice.talk).foregroundStyle(Theme.soft)
            } else {
                Text(voice.choices.needsName ? "Say \u{201C}\(voice.choices.ownName), next set\u{201D}" : "Say \u{201C}Next set\u{201D}").foregroundStyle(Theme.soft)
            }
        }
    }

    /// The end is the newest.
    private func quote(_ text: String) -> some View { Text("\u{201C}\(text)\u{201D}").truncationMode(.head) }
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

/// What helps when nothing is heard.
private struct MicrophoneChoices: View {
    @ObservedObject var voice: VoiceControl
    @ObservedObject var microphones: Microphones

    var body: some View {
        MicrophonePicker(voice: voice, microphones: microphones).pickerStyle(.inline)
        Divider()
        Button("Sound Settings\u{2026}", action: SystemPlace.sound.open)
        Button("Microphone Privacy\u{2026}", action: SystemPlace.privacy.open)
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

    @ViewState private var showsPhrases = false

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
            Text(heard).foregroundStyle(voice.trouble == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.alert))
                .lineLimit(2, reservesSpace: true).truncationMode(.head).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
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
        Picker("Answer with", selection: $voice.choices.answer) { ForEach(VoiceControl.Choices.Answer.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
    }
}
