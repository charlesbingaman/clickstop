import Shoots
import SwiftUI

/// Says what Lightroom Classic needs, with the button that fixes it.
struct LightroomStatus: View {
    @ObservedObject var lightroom: LightroomLink

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message).fixedSize(horizontal: false, vertical: true)
            if lightroom.waiting > 0 {
                Text("\(lightroom.waiting) waiting").monospacedDigit()
            }
            if let problem = lightroom.problem {
                Text(problem).foregroundStyle(Theme.alert).fixedSize(horizontal: false, vertical: true)
            }
            switch lightroom.state {
            case .needsSetup:
                Button("Set Up Lightroom Classic", action: lightroom.setUp)
            case .closed:
                Button("Open Lightroom Classic", action: lightroom.open)
            case .notInstalled, .needsPlugin, .ready:
                EmptyView()
            }
            if lightroom.failed > 0 {
                Text("\(lightroom.failed) could not be added. The files are safe in their folder.").foregroundStyle(Theme.alert)
                Button("Try Again", action: lightroom.retryFailed)
            }
        }
    }

    private var message: String {
        switch lightroom.state {
        case .notInstalled:
            return "Lightroom Classic is not on this Mac."
        case .needsSetup:
            return "Lightroom Classic needs a small plug-in from Detent, once."
        case .closed:
            return "Photos wait here and are added when Lightroom Classic opens."
        case .needsPlugin:
            return "Quit and reopen Lightroom Classic. If this message stays, choose File > Plug-in Manager, select Detent and click Enable."
        case .ready:
            return "Connected. Photos stay in their folder and Lightroom adds them where they are, with no second copy."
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
            if presets.isEmpty { Text("The list appears once Lightroom Classic has run with the Detent plug-in.") }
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
