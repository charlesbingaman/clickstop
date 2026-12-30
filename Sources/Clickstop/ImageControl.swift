import Cameras
import SwiftUI
import Words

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
                guard choices.count > 1 else { throw Fault.text(loc("This camera does not take a color temperature from the computer.")) }
                let best = try await NeutralSearch.run(choices) { value in
                    try await camera.setAndWait(.kelvin, to: value)
                    // The live view follows a few frames behind.
                    guard let patch = await model.live.patch(after: 6) else { throw Fault.text(loc("The live view stopped.")) }
                    guard let warmth = NeutralSearch.warmth(red: patch.red, green: patch.green, blue: patch.blue) else {
                        throw Fault.text(loc("That place is too dark or too bright. Tap something gray or white in even light."))
                    }
                    return warmth
                }
                if let best { try await camera.setAndWait(.kelvin, to: best) }
            } catch {
                if let before { try? await camera.setAndWait(.whiteBalance, to: before) }
                model.report(loc("The white balance was not changed. \(error.localizedDescription)"))
            }
        }
    }

    enum Fault: LocalizedError {
        case text(String)
        var errorDescription: String? { if case .text(let text) = self { text } else { nil } }
    }
}
