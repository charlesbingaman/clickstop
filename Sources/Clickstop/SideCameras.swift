import Cameras
import Ingest
import Shoots
import SwiftUI
import Words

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
    @Published private(set) var waiting: [Waiting] = []

    struct Waiting {
        let object: CameraObject
        let place: Place
        let since = ContinuousClock.now
        /// The connection was lost in between. The camera's name for the photo may have changed since, so it is checked first.
        var isReturning = false
    }

    /// Copies a photo, and says whether that worked.
    var onPhoto: ((SideCamera, Waiting) async throws -> Void)?
    /// The camera can be used from now on.
    var onReady: ((SideCamera) -> Void)?
    var place: ((CameraObject, SideCamera) -> Place)?
    var onLost: ((SideCamera, any Error) -> Void)?
    var onMovie: ((SideCamera, CameraObject) -> Void)?
    var copiesOnlyJPEG: (() -> Bool)?
    /// A RAW stays on the card, because its JPEG is on the Mac.
    var onStay: ((CameraObject, SideCamera) -> Void)?
    /// The last photos whose JPEG is on the Mac.
    private var saved: [String] = []
    /// Goes with the camera when it comes on screen.
    private(set) var coming: ComingPhotos
    private var isShooting = false
    private var isLinkLost = false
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
    /// - Returns: the photos that could not be copied, because the connection is gone.
    @discardableResult func pause(isLost: Bool = false) async -> [Waiting] {
        watcher?.cancel()
        await watcher?.value
        if isLost {
            isLinkLost = true
            let last = await lastPhotos()
            waiting += last
        }
        while !waiting.isEmpty, !isLinkLost { try? await Task.sleep(for: .milliseconds(50)) }
        copier?.cancel()
        await copier?.value
        defer { waiting = [] }
        return waiting
    }

    /// Announced in the last moment, and not taken over yet.
    func lastPhotos() async -> [Waiting] {
        guard let place else { return [] }
        return await session.takePendingObjects().filter { !$0.isMovie }.map { Waiting(object: $0, place: place($0, self), isReturning: true) }
    }

    /// Photos that waited while the camera was away.
    func take(_ photos: [(object: CameraObject, place: Place)]) {
        waiting += photos.map { Waiting(object: $0.object, place: $0.place, isReturning: true) }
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

    /// A RAW and its JPEG are one photo.
    var photosWaiting: Int { Set(waiting.map { Self.photo($0.object) }).count }

    var hasPhotosOnTheWay: Bool { isShooting || !waiting.isEmpty || coming.areExpected() }

    private func watch() async {
        var lastKeepAwake = ContinuousClock.now
        var faults = 0
        do {
            if !isReady { try await session.open() }
            isReady = true
            onReady?(self)
        } catch {
            if !Task.isCancelled { onLost?(self, error) }
            return
        }
        while !Task.isCancelled {
            do {
                try await session.pollEvents()
                let latest = await session.status
                if latest != camera { camera = latest }
                for object in await session.takePendingObjects() {
                    if object.isMovie {
                        onMovie?(self, object)
                        continue
                    }
                    coming.arrived(object.fileName)
                    if let place = place?(object, self) { waiting.append(Waiting(object: object, place: place)) }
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
            guard let next = next() else {
                try? await Task.sleep(for: .milliseconds(50))
                continue
            }
            do {
                try await onPhoto?(self, next)
                if !Self.isRaw(next.object) { saved = saved.suffix(4) + [Self.photo(next.object)] }
            } catch {
                // What is left waits for the camera to come back.
                if CameraError.isLinkLost(error) { isLinkLost = true }
                if isLinkLost { return }
            }
            waiting.removeAll { $0.object.fileName == next.object.fileName && $0.since == next.since }
        }
    }

    private static func isRaw(_ object: CameraObject) -> Bool { RawHold<CameraObject>.isRaw(object.fileName) }
    /// The same for the RAW and the JPEG of a photo.
    private static func photo(_ object: CameraObject) -> String { (object.fileName as NSString).deletingPathExtension }

    /// The next file to copy. If only JPEGs are wanted, a RAW waits for its JPEG, and is copied if none comes.
    private func next() -> Waiting? {
        guard copiesOnlyJPEG?() == true else { return waiting.first }
        // A file that is only in the camera's memory would be lost.
        let raws = waiting.map(\.object).filter { Self.isRaw($0) && !$0.isHeldForHost }
        for raw in raws where saved.contains(Self.photo(raw)) {
            waiting.removeAll { $0.object.fileName == raw.fileName }
            onStay?(raw, self)
        }
        return waiting.first { file in
            guard Self.isRaw(file.object), !file.object.isHeldForHost else { return true }
            return ContinuousClock.now - file.since > .seconds(5)
                && !waiting.contains { !Self.isRaw($0.object) && Self.photo($0.object) == Self.photo(file.object) }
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
        guard side.isReady else { return loc("Connecting…") }
        let parts = [side.camera.battery.map { loc("Battery \($0)%") }, side.camera.photosLeft.map { loc("\($0.formatted()) photos left") },
                     side.waiting.isEmpty ? nil : loc("copying \(side.waiting.count)")]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        LabeledContent {
            Button("Switch") { use(side) }.help("The live view and the dials change to this camera").disabled(!side.isReady || !canSwitch)
        } label: {
            Text(side.name)
            Text(state).monospacedDigit()
        }
    }
}
