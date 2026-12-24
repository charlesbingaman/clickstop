import Cameras
import SwiftUI

/// Sets the color temperature from a gray or white thing in the live view.
@MainActor
final class NeutralPicker: ObservableObject {
    /// Whether the next tap on the live view chooses the gray thing.
    @Published var isPicking = false
    @Published private(set) var isWorking = false

    func begin() { isPicking = true }

    /// - Parameter place: as fractions of the picture on screen.
    func pick(at place: CGPoint, on model: ShootingModel) {
        guard !isWorking, let camera = model.remote else { return }
        isPicking = false
        isWorking = true
        Task {
            defer {
                isWorking = false
                model.live.probe = nil
            }
            let before = model.camera.values[.whiteBalance]
            do {
                model.live.probe = place
                // Sets the camera to a temperature first, because only then does it offer them.
                try await camera.setAndWait(.whiteBalance, to: SettingValue("Kelvin"))
                let choices = await camera.status.choices[.kelvin] ?? []
                guard choices.count > 1 else { throw Fault.text("This camera does not take a color temperature from the computer.") }
                let best = try await NeutralSearch.run(choices) { value in
                    try await camera.setAndWait(.kelvin, to: value)
                    // The live view follows a few frames behind.
                    guard let patch = await model.live.patch(after: 6) else { throw Fault.text("The live view stopped.") }
                    guard let warmth = NeutralSearch.warmth(red: patch.red, green: patch.green, blue: patch.blue) else {
                        throw Fault.text("That place is too dark or too bright. Tap something gray or white in even light.")
                    }
                    return warmth
                }
                if let best { try await camera.setAndWait(.kelvin, to: best) }
            } catch {
                if let before { try? await camera.setAndWait(.whiteBalance, to: before) }
                model.report("The white balance was not changed. \(error.localizedDescription)")
            }
        }
    }

    enum Fault: LocalizedError {
        case text(String)
        var errorDescription: String? { if case .text(let text) = self { text } else { nil } }
    }
}

/// The camera settings that need words more than a dial.
struct ImagePanel: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var neutral: NeutralPicker
    let close: () -> Void

    var body: some View {
        Form {
            Section("Color") {
                SettingPicker(model: model, setting: .whiteBalance)
                if model.value(of: .whiteBalance)?.name == "Kelvin" { SettingPicker(model: model, setting: .kelvin) }
                LabeledContent("From something gray") {
                    Button("Pick in Live View", systemImage: "eyedropper") {
                        neutral.begin()
                        close()
                    }
                    .disabled(!model.hasFrame || neutral.isWorking)
                }
                SettingPicker(model: model, setting: .pictureStyle)
            }
            Section("Files") { SettingPicker(model: model, setting: .quality) }
            Section("Metering, Drive and Focus") {
                SettingPicker(model: model, setting: .metering)
                SettingPicker(model: model, setting: .drive)
                SettingPicker(model: model, setting: .focusMode)
                SettingPicker(model: model, setting: .focusArea)
            }
        }
        .formStyle(.grouped)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .disabled(!model.isConnected)
    }
}
