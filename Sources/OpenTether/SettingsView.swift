import CanonPTP
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: ShootingModel

    var body: some View {
        Form {
            Section("Shutter count") {
                switch model.state.shutterCount {
                case .exact(let count):
                    LabeledContent("Shutter count", value: count.formatted())
                case .upTo(let mechanical, let total):
                    LabeledContent("Mechanical shutter", value: range(mechanical))
                    if model.photoTotal == nil { LabeledContent("All photos", value: range(total)) }
                case nil:
                    Text(model.isConnected ? "This camera has not given its shutter count." : "Connect a camera to see its shutter count.")
                        .foregroundStyle(.secondary)
                }
                if let total = model.photoTotal {
                    LabeledContent("All photos, at your last shot", value: total.formatted())
                }
                if model.canRequestShutterCount {
                    Button("Read shutter count", action: model.readShutterCount).frame(minHeight: 44)
                }
            }
            .monospacedDigit()
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The camera rounds up to the next thousand, so the true number lies in a range.
    private func range(_ upper: UInt32) -> String {
        upper < 1000 ? upper.formatted() : "\((upper - 999).formatted()) to \(upper.formatted())"
    }
}
