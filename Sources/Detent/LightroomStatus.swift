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
                Button("Set up Lightroom Classic", action: lightroom.setUp).buttonStyle(WideButton())
            case .closed:
                Button("Open Lightroom Classic", action: lightroom.open).buttonStyle(WideButton())
            case .notInstalled, .needsPlugin, .ready:
                EmptyView()
            }
            if lightroom.failed > 0 {
                Text("\(lightroom.failed) could not be added. The files are safe in their folder.").foregroundStyle(Theme.alert)
                Button("Try again", action: lightroom.retryFailed).buttonStyle(WideButton())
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

/// Tall enough for a finger.
struct WideButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(configuration.isPressed ? Theme.key : .clear, in: RoundedRectangle(cornerRadius: Theme.control))
            .overlay(RoundedRectangle(cornerRadius: Theme.control).strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
    }
}
