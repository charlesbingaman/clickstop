import Shoots
import SwiftUI
import Words

/// Says what Lightroom Classic needs, with the button that fixes it.
struct LightroomStatus: View {
    @ObservedObject var lightroom: LightroomLink

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message).fixedSize(horizontal: false, vertical: true)
            if lightroom.waiting > 0 {
                Text(loc("\(lightroom.waiting) waiting")).monospacedDigit()
            }
            if let problem = lightroom.problem {
                Text(problem).foregroundStyle(Theme.alert).fixedSize(horizontal: false, vertical: true)
            }
            switch lightroom.state {
            case .needsSetup:
                Button("Set Up Lightroom Classic", action: lightroom.setUp)
            case .closed:
                Button("Open Lightroom Classic", action: lightroom.open)
            case .notInstalled, .starting, .needsReopening, .turnedOff, .notAnswering, .ready:
                EmptyView()
            }
            if lightroom.failed > 0 {
                Text(loc("\(lightroom.failed) could not be added. The files are safe in their folder.")).foregroundStyle(Theme.alert)
                Button("Try Again", action: lightroom.retryFailed)
            }
        }
    }

    private var message: String {
        switch lightroom.state {
        case .notInstalled:
            return loc("Lightroom Classic is not on this Mac.")
        case .needsSetup:
            return loc("Lightroom Classic needs a small plug-in from Clickstop, once.")
        case .closed:
            return loc("Photos wait here and are added when Lightroom Classic opens.")
        case .starting:
            return loc("Lightroom Classic is opening.")
        case .needsReopening:
            return loc("The Clickstop plug-in is new. Quit and reopen Lightroom Classic once to start it.")
        case .turnedOff:
            return loc("The Clickstop plug-in is turned off. In Lightroom Classic, choose File > Plug-in Manager, select Clickstop and click Enable.")
        case .notAnswering:
            return loc("The Clickstop plug-in is installed but does not answer. In Lightroom Classic, choose Library > Plug-in Extras > Clickstop Status to start it.")
        case .ready:
            return loc("Connected. Photos stay in their folder and Lightroom adds them where they are, with no second copy.")
        }
    }
}

/// The look for photos that Lightroom Classic adds.
struct PresetPicker: View {
    @Binding var preset: LightroomPreset?
    @ObservedObject var lightroom: LightroomLink
    @ViewState private var presets: [LightroomPreset] = []

    var body: some View {
        let folders = Dictionary(grouping: presets, by: \.folder)
        Picker(selection: $preset) {
            Text("None").tag(LightroomPreset?.none)
            if let preset, !presets.contains(preset) { Text(preset.name).tag(LightroomPreset?.some(preset)) }
            ForEach(folders.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { folder in
                Section(folder) { ForEach(folders[folder] ?? []) { Text($0.name).tag(LightroomPreset?.some($0)) } }
            }
        } label: {
            Text("Develop preset")
            if presets.isEmpty { Text("The list appears once Lightroom Classic has run with the Clickstop plug-in.") }
        }
        .task {
            presets = lightroom.presets()
            lightroom.askForPresets()
            // The plug-in answers within a second or two, and long lists take longer.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let new = lightroom.presets()
                if new != presets { presets = new }
            }
        }
    }
}
