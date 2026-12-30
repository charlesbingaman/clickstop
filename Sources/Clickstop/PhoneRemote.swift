import Cameras
import ClientPage
import SwiftUI
import Words

/// Controls the camera from the browser of any phone or tablet, through this Mac.
@MainActor
final class PhoneRemote: ObservableObject {
    static let window = "remote"

    /// Another port and another code than the client's page, so that one link never opens the other.
    let page = PageShare(port: 8322, shortPort: 80)
    weak var model: ShootingModel?

    func share() {
        guard model?.purchases.allows() != false else { return }
        page.start(RemotePageServer(source: RemoteDesk(remote: self)), isOneTime: true)
    }

    // MARK: What the phone shows

    func state() -> RemoteState {
        var state = RemoteState()
        guard let model else { return state }
        state.shoot = model.shoots.current?.title ?? ""
        state.problem = model.problem
        state.photos = model.desk.items.lazy.filter { $0.record.finished != nil }.prefix(60).map { photo in
            let marks = model.marks[photo.id]
            return RemotePhoto(id: ClientReview.id(of: photo), name: photo.name, stars: marks.stars, flag: marks.flag?.rawValue)
        }
        guard model.isConnected else { return state }
        let camera = model.camera
        state.camera = model.cameraName
        state.battery = camera.battery
        state.photosLeft = camera.photosLeft
        state.dials = CameraSetting.standardDials.filter { $0 != .exposureCompensation || camera.canTurn($0) }.map(dial)
        state.lists = ([.mode, .kelvin] + CameraSetting.forTiles).compactMap(list)
        state.hasLiveView = model.hasFrame
        state.canFocus = model.focus.canAim && !model.isZoomed
        state.canRecord = model.canRecord
        state.isShooting = model.isShooting
        state.isRecording = camera.isRecording
        if model.series.isRunning { state.shutter = loc("Stop Series") } else if !model.series.plan.isJustOnePhoto { state.shutter = loc("Start Series") }
        state.focus = model.focus.target.map { target in
            let result = switch target.result {
            case .working: "working"
            case .focused: "focused"
            case .failed: "failed"
            }
            return RemoteState.Focus(x: target.place.x, y: target.place.y, result: result)
        }
        return state
    }

    private func dial(_ setting: CameraSetting) -> RemoteSetting {
        guard let model else { return RemoteSetting(id: setting.rawValue, title: setting.title, value: "", choices: [], place: nil) }
        let scale = model.camera.canTurn(setting) ? model.camera.scale(of: setting) : []
        return RemoteSetting(id: setting.rawValue, title: setting.title, value: model.inUse(setting)?.title ?? "\u{2013}", choices: scale.map(\.title),
                             place: scale.isEmpty ? nil : model.place(of: setting),
                             stops: scale.indices.filter { scale[$0].isFullStop(in: setting) },
                             isAuto: model.isAutomatic(setting), canBeAuto: model.camera.canBeAuto(setting))
    }

    private func list(_ setting: CameraSetting) -> RemoteSetting? {
        guard let model, let choices = model.camera.choices[setting], choices.count > 1, let value = model.value(of: setting) else { return nil }
        return RemoteSetting(id: setting.rawValue, title: setting.rowTitle, value: value.title, choices: choices.map(\.title), place: choices.firstIndex(of: value))
    }

    /// Turned as it is on the Mac, and without the assistants.
    func frame() -> RemoteFrame? {
        guard let model, let jpeg = model.live.jpeg else { return nil }
        return RemoteFrame(jpeg: model.turn.noted(in: jpeg), number: model.live.count)
    }

    func picture(of id: String, size: Int) async -> Data? { await model?.client.picture(of: id, size: size) }

    // MARK: What it does

    /// The same ways as on the Mac, with the same limits.
    func perform(_ action: RemoteAction) -> Bool {
        guard let model else { return false }
        switch action {
        case .shutter(let autofocus):
            let stops = model.camera.isRecording || model.series.isRunning
            guard model.isConnected, stops || !model.isShooting, !model.isSwitchingMovie else { return false }
            model.pressShutter(autofocus: autofocus)
        case .movie:
            guard model.canRecord else { return false }
            model.toggleMovie()
        case .set(let name, let value):
            guard model.isConnected, let setting = CameraSetting(rawValue: name),
                  let new = model.camera.choices[setting]?.first(where: { $0.name == value }) else { return false }
            model.set(setting, to: new)
        case .reset(let name):
            guard model.isConnected, let setting = CameraSetting(rawValue: name), model.camera.resetValue(of: setting) != nil else { return false }
            model.reset(setting)
        case .focus(let x, let y):
            guard model.isConnected, model.focus.canAim, !model.isZoomed, !model.isShooting else { return false }
            model.focus.focus(at: CGPoint(x: x, y: y))
        case .stars(let id, let stars):
            guard let photo = model.client.photo(id) else { return false }
            var marks = model.marks[photo.id]
            marks.stars = stars
            model.marks.set(marks, for: photo.id)
        case .flag(let id, let flag):
            guard let photo = model.client.photo(id) else { return false }
            var marks = model.marks[photo.id]
            marks.flag = flag.flatMap { .init(rawValue: $0) }
            model.marks.set(marks, for: photo.id)
        }
        return true
    }
}

/// Lets the page's server, which runs beside the app, ask on the main thread.
private struct RemoteDesk: RemotePageSource {
    weak var remote: PhoneRemote?

    init(remote: PhoneRemote) { self.remote = remote }

    func state() async -> RemoteState { await remote?.state() ?? RemoteState() }
    func frame() async -> RemoteFrame? { await remote?.frame() }
    func picture(of id: String, size: Int) async -> Data? { await remote?.picture(of: id, size: size) }
    func perform(_ action: RemoteAction) async -> Bool { await remote?.perform(action) ?? false }
}

struct PhoneRemoteView: View {
    let remote: PhoneRemote

    var body: some View {
        Form {
            Section {
                PageShareRows(page: remote.page, title: loc("Control from phone or tablet"), share: remote.share)
            } footer: {
                Text("Works in the browser of any phone or tablet on the same network, without an app. A code lets in one device and is then used up. Whoever is in can take photos and change settings until you remove them here or turn this off. Everything is encrypted.")
                    .formFooter()
            }
        }
        .formStyle(.grouped)
        .scrollIndicators(.never)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
