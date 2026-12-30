import AppKit
import Vision
import Words

/// Names the sets after barcodes and QR codes that are held into the live view, so that
/// nobody has to type a product number.
@MainActor
final class CodeReader: ObservableObject {
    @Published var isOn = false { didSet { if isOn != oldValue { isOn ? start() : reading?.cancel() } } }
    /// The newest code that named a set.
    @Published private(set) var last: String?

    weak var model: ShootingModel?
    private var reading: Task<Void, Never>?

    private func start() {
        last = nil
        reading = Task {
            var seen: String?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let model, !model.series.isRunning, !model.isShooting, model.shoots.current != nil, let jpeg = model.live.jpeg else { continue }
                let code = await Self.read(jpeg)
                defer { seen = code }
                // Read the same way twice, because a blurred code can be misread.
                guard !Task.isCancelled, let code, code == seen, code != last else { continue }
                last = code
                model.shoots.start(set: code)
                NSSound(named: "Tink")?.play()
                NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                     userInfo: [.announcement: loc("The set is now \(code)"), .priority: NSAccessibilityPriorityLevel.high.rawValue])
            }
        }
    }

    /// The largest code in the picture, as text that can name a folder.
    nonisolated private static func read(_ jpeg: Data) async -> String? {
        let request = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(data: jpeg).perform([request])
        let largest = request.results?.filter { $0.confidence > 0.5 && $0.payloadStringValue != nil }
            .max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
        // A folder name must stay short, and a line break or a slash has no place in one.
        let text = largest?.payloadStringValue?.components(separatedBy: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\")))
            .filter { !$0.isEmpty }.joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: " .")) ?? ""
        return text.isEmpty ? nil : String(text.prefix(60))
    }
}
