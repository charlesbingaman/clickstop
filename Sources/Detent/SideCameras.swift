import Cameras
import Shoots
import SwiftUI

/// A camera that is connected beside the one on screen. It takes photos with the others, and what it takes is copied too.
@MainActor
final class SideCamera: ObservableObject, Identifiable {
    let id: CameraID
    let name: String
    let driver: CameraDriver
    let session: any RemoteCamera
    @Published private(set) var camera = CameraStatus()
    @Published private(set) var isReady: Bool
    /// Photos that are not on the Mac yet.
    @Published private(set) var waiting: [(object: CameraObject, place: Place)] = []

    /// Copies a photo, and says whether that worked.
    var onPhoto: ((SideCamera, CameraObject, Place) async throws -> Void)?
    var place: ((CameraObject, SideCamera) -> Place)?
    var onLost: ((SideCamera, any Error) -> Void)?
    /// Goes with the camera when it comes on screen.
    private(set) var coming: ComingPhotos
    private var isShooting = false
    private var watcher: Task<Void, Never>?
    private var copier: Task<Void, Never>?

    /// - Parameter isOpen: whether the session was in use already.
    init(id: CameraID, name: String, driver: CameraDriver, session: any RemoteCamera, isOpen: Bool, coming: ComingPhotos = ComingPhotos()) {
        (self.id, self.name, self.driver, self.session, self.coming) = (id, name, driver, session, coming)
        isReady = isOpen
    }

    func start() {
        watcher = Task { await self.watch() }
        copier = Task { await self.copy() }
    }

    /// Ends the work here once all photos are copied, but not the connection.
    /// - Parameter isLost: whether the connection is gone, and nothing more can be copied.
    func pause(isLost: Bool = false) async {
        watcher?.cancel()
        await watcher?.value
        if isLost { waiting = [] }
        while !waiting.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
        copier?.cancel()
        await copier?.value
    }

    /// The button is pressed at the same time on every camera, as far as USB allows.
    func takePhoto(autofocus: Bool) -> Task<Void, any Error> {
        isShooting = true
        coming.pressed(on: camera)
        return Task {
            defer { isShooting = false }
            do {
                try await session.takePhoto(autofocus: autofocus)
                coming.released(on: camera)
            } catch {
                coming.failed()
                throw error
            }
        }
    }

    var hasPhotosOnTheWay: Bool { isShooting || !waiting.isEmpty || coming.areExpected() }

    private func watch() async {
        var lastKeepAwake = ContinuousClock.now
        var faults = 0
        do {
            if !isReady { try await session.open() }
            isReady = true
        } catch {
            if !Task.isCancelled { onLost?(self, error) }
            return
        }
        while !Task.isCancelled {
            do {
                try await session.pollEvents()
                let latest = await session.status
                if latest != camera { camera = latest }
                for object in await session.takePendingObjects() where !object.isMovie {
                    coming.arrived(object.fileName)
                    if let place = place?(object, self) { waiting.append((object, place)) }
                }
                if ContinuousClock.now - lastKeepAwake > .seconds(10) {
                    lastKeepAwake = .now
                    try await session.keepAwake()
                }
                faults = 0
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                if Task.isCancelled { return }
                faults += 1
                if CameraError.isLinkLost(error) || faults == 15 { onLost?(self, error); return }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func copy() async {
        while !Task.isCancelled {
            guard let next = waiting.first else {
                try? await Task.sleep(for: .milliseconds(50))
                continue
            }
            do {
                try await onPhoto?(self, next.object, next.place)
            } catch {
                if CameraError.isLinkLost(error) { waiting = []; return }
            }
            if !waiting.isEmpty { waiting.removeFirst() }
        }
    }
}

/// The cameras that are connected, when there is more than one.
struct CameraList: View {
    @ObservedObject var model: ShootingModel

    var body: some View {
        if !model.others.isEmpty {
            Section("Cameras") {
                if let name = model.cameraName {
                    LabeledContent(name) { Label("On screen", systemImage: "checkmark").foregroundStyle(.secondary) }
                }
                ForEach(model.others) { SideCameraRow(side: $0, use: model.use, canSwitch: model.canSwitchCamera) }
                Toggle("Take photos with all cameras", isOn: $model.firesAll)
            }
        }
    }
}

private struct SideCameraRow: View {
    @ObservedObject var side: SideCamera
    let use: (SideCamera) -> Void
    let canSwitch: Bool

    private var state: String {
        guard side.isReady else { return "Connecting…" }
        let parts = [side.camera.battery.map { "Battery \($0)%" }, side.camera.photosLeft.map { "\($0.formatted()) photos left" },
                     side.waiting.isEmpty ? nil : "copying \(side.waiting.count)"]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        LabeledContent {
            Button("Show") { use(side) }.disabled(!side.isReady || !canSwitch)
        } label: {
            Text(side.name)
            Text(state).monospacedDigit()
        }
    }
}
