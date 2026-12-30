import AppKit
import ClientPage
import ImageIO
import LiveTools
import Shoots
import SwiftUI
import UniformTypeIdentifiers
import Words

/// What the client sees and says: on a second display, and on phones and tablets in the studio.
@MainActor
final class ClientReview: ObservableObject {
    struct Feedback: Codable, Equatable {
        var isLoved = false
        var notes: [ClientNote] = []
    }

    /// What a client's heart does to the photo's marks.
    enum LoveMark: String, CaseIterable {
        case nothing = "Nothing", pick = "Pick", fiveStars = "5 Stars", purple = "Purple Label"
    }

    enum Source: String, CaseIterable { case photo = "Photos", live = "Live View" }

    @Published var isOpen = false
    /// By the photo's place on disk, without its file extension.
    @Published private(set) var feedback: [String: Feedback] = [:]
    @Published private(set) var problem: String?
    @Published private(set) var isDisplaying = false
    /// The window for the client's display. SwiftUI keeps a closed window, and does not say that it closed.
    private weak var window: NSWindow?
    private var closing: NSObjectProtocol?
    private var mainClosing: NSObjectProtocol?
    @AppStorage("clientLoveMark", store: Storage.defaults) var loveMark = LoveMark.purple
    @AppStorage("clientSource", store: Storage.defaults) var source = Source.photo
    @AppStorage("clientShowsNames", store: Storage.defaults) var showsNames = true
    @AppStorage("clientShowsCrop", store: Storage.defaults) var showsCrop = true
    @AppStorage("clientShowsOverlays", store: Storage.defaults) var showsOverlays = false

    weak var model: ShootingModel?
    let page = PageShare(port: 8321)
    private var pictures = NSCache<NSString, NSData>()
    private static let file = Storage.folder.appendingPathComponent("client.json")

    init() {
        pictures.totalCostLimit = 200_000_000
        if let data = try? Data(contentsOf: Self.file) {
            feedback = (try? JSONDecoder().decode([String: Feedback].self, from: data)) ?? [:]
        }
    }

    subscript(photo: CullItem) -> Feedback { feedback[photo.id.path] ?? Feedback() }

    func change(_ photo: CullItem, _ body: (inout Feedback) -> Void) {
        var new = self[photo]
        body(&new)
        feedback[photo.id.path] = new == Feedback() ? nil : new
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(feedback).write(to: Self.file, options: .atomic)
        } catch {
            problem = loc("The client's remarks are not saved. \(error.localizedDescription)")
        }
    }

    // MARK: Display

    func isDisplaying(in window: NSWindow) {
        isDisplaying = true
        guard self.window !== window else { return }
        self.window = window
        if let closing { NotificationCenter.default.removeObserver(closing) }
        closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isDisplaying = false }
        }
    }

    /// The client's window has no use of its own, and would keep the app open.
    func close(with main: NSWindow) {
        if let mainClosing { NotificationCenter.default.removeObserver(mainClosing) }
        mainClosing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: main, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.window?.close() }
        }
    }

    func display(_ isOn: Bool, open: OpenWindowAction) {
        guard isOn else {
            window?.close()
            return
        }
        open(id: "client")
        if let window { isDisplaying(in: window) }
    }

    func hide() { window?.close() }

    // MARK: Page

    func share() {
        guard model?.purchases.allows() != false else { return }
        page.start(ClientPageServer(source: ClientDesk(review: self)), isOneTime: false)
    }

    // MARK: Answers for the page

    /// Short, and says nothing about folders on the Mac.
    static func id(of photo: CullItem) -> String {
        String(photo.id.path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }, radix: 36)
    }

    func photo(_ id: String) -> CullItem? { model?.desk.items.first { Self.id(of: $0) == id } }

    fileprivate func state() -> ClientState {
        guard let model else { return ClientState(title: "", photos: [], hasLiveView: false, shown: nil) }
        let photos = model.desk.items.prefix(500).map { photo in
            ClientPhoto(id: Self.id(of: photo), name: photo.name, isLoved: self[photo].isLoved, notes: self[photo].notes)
        }
        return ClientState(title: model.shoots.current?.title ?? loc("Photos"), photos: photos, hasLiveView: model.hasFrame,
                           shown: model.desk.current.map(Self.id))
    }

    func picture(of id: String, size: Int) async -> Data? {
        let key = "\(id)-\(size)" as NSString
        if let ready = pictures.object(forKey: key) { return ready as Data }
        guard let file = photo(id)?.record.finished, let data = await Self.shrink(file, to: size) else { return nil }
        pictures.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }

    fileprivate func liveView() -> Data? { model.flatMap { model in model.live.jpeg.map(model.turn.noted) } }

    fileprivate func love(_ id: String, _ isLoved: Bool) -> Bool {
        guard let model, let photo = photo(id) else { return false }
        guard self[photo].isLoved != isLoved else { return true }
        change(photo) { $0.isLoved = isLoved }
        let mark = loveMark
        var marks = model.marks[photo.id]
        switch mark {
        case .nothing: break
        case .pick: marks.flag = isLoved ? .pick : marks.flag == .pick ? nil : marks.flag
        case .fiveStars: marks.stars = isLoved ? 5 : marks.stars == 5 ? 0 : marks.stars
        case .purple: marks.color = isLoved ? .purple : marks.color == .purple ? nil : marks.color
        }
        // Not a step of the photographer's own, so Command-Z must not take it back by surprise.
        if marks != model.marks[photo.id] { model.marks.set(marks, for: photo.id) }
        return true
    }

    fileprivate func note(_ note: ClientNote, on id: String) -> Bool {
        guard let photo = photo(id), self[photo].notes.count < 50 else { return false }
        change(photo) { $0.notes.append(note) }
        return true
    }

    /// Without the camera's notes, which can hold a place or a serial number.
    nonisolated private static func shrink(_ file: URL, to size: Int) async -> Data? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        func thumbnail(_ creation: CFString) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [creation: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                            kCGImageSourceThumbnailMaxPixelSize: size] as CFDictionary)
        }
        var image = thumbnail(kCGImageSourceCreateThumbnailFromImageIfAbsent)
        if image.map({ max($0.width, $0.height) < size }) ?? true { image = thumbnail(kCGImageSourceCreateThumbnailFromImageAlways) ?? image }
        let output = NSMutableData()
        guard let image, let target = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(target) ? output as Data : nil
    }
}

/// Lets the page's server, which runs beside the app, ask on the main thread.
private struct ClientDesk: ClientPageSource {
    weak var review: ClientReview?

    init(review: ClientReview) { self.review = review }

    func state() async -> ClientState { await review?.state() ?? ClientState(title: "", photos: [], hasLiveView: false, shown: nil) }
    func picture(of id: String, size: Int) async -> Data? { await review?.picture(of: id, size: size) }
    func liveView() async -> Data? { await review?.liveView() }
    func love(_ id: String, _ isLoved: Bool) async -> Bool { await review?.love(id, isLoved) ?? false }
    func note(_ note: ClientNote, on id: String) async -> Bool { await review?.note(note, on: id) ?? false }
}

// MARK: Second display

/// A window without any controls, for the client to look at.
struct ClientDisplay: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @ObservedObject var client: ClientReview
    @ObservedObject var desk: PhotoDesk
    /// Its own, so that the photographer can look closely without the client seeing it.
    @StateObject private var zoom = ZoomState()

    var body: some View {
        ZStack {
            Theme.photoGround
            if client.source == .live, model.hasFrame {
                ClientLive(live: model.live)
                    .scaleEffect(x: settings.choices.isMirrored ? -1 : 1)
                    .overlay {
                        if !model.isZoomed {
                            if client.showsOverlays, settings.choices.showsGuides { OverlayDrawing(overlays: settings.choices.overlaySet.overlays) }
                            if client.showsCrop { CropDrawing(crop: settings.choices.overlaySet.crop) }
                        }
                    }
            } else if let photo = desk.current, let combined = desk.combined {
                CombinedForClient(preview: combined, waiting: desk.picture, zoom: zoom, turn: model.marks.turn(of: photo.id))
            } else if let photo = desk.current {
                let turn = model.marks.turn(of: photo.id)
                PhotoCanvas(picture: desk.picture, full: nil, size: photo.record.size(cropped: desk.crop(of: photo)), zoom: zoom, turn: turn)
                    .aspectRatio(desk.shape(of: photo), contentMode: .fit)
                    .overlay { if client.showsCrop { CropDrawing(crop: settings.choices.overlaySet.crop) } }
                    .allowsHitTesting(false)
            } else if let image = model.lastPhotoImage {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .overlay { if client.showsCrop { CropDrawing(crop: settings.choices.overlaySet.crop) } }
            } else {
                Text(model.shoots.current?.title ?? "").font(Theme.display(44)).foregroundStyle(Theme.onPhotoGround)
            }
        }
        .overlay(alignment: .bottom) {
            if client.showsNames, client.source == .photo, let name = (desk.current ?? desk.items.first)?.name {
                Text(name).font(Theme.text(15)).padding(.horizontal, 16).frame(height: 36)
                    .captionGround(in: Capsule()).padding(20)
            }
        }
        .ignoresSafeArea()
        .background(WindowFinder(found: moveToOtherDisplay))
    }

    /// Fills the display that the shooting window is not on. With one display it stays a window.
    private func moveToOtherDisplay(_ window: NSWindow?) {
        guard let window else { return }
        DispatchQueue.main.async { client.isDisplaying(in: window) }
        guard let main = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("main") == true })?.screen ?? NSScreen.main,
              let other = NSScreen.screens.first(where: { $0 != main }) else { return }
        DispatchQueue.main.async {
            window.setFrame(other.visibleFrame, display: true)
            if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        }
    }
}

private struct ClientLive: View {
    @ObservedObject var live: LivePicture

    var body: some View {
        if let frame = live.frame { Image(decorative: frame, scale: 1).resizable().scaledToFit() }
    }
}

/// What the client wrote, at the places they tapped.
struct ClientPins: View {
    let notes: [ClientNote]
    var turn = LiveTurn.none
    var crop: PhotoCrop?

    var body: some View {
        GeometryReader { space in
            ForEach(Array(notes.enumerated()), id: \.offset) { index, note in
                let place = turn.shown(crop?.inner(CGPoint(x: note.x, y: note.y)) ?? CGPoint(x: note.x, y: note.y))
                Text("\(index + 1)").font(Theme.text(14, .semibold)).foregroundStyle(Theme.onAccent)
                    .frame(width: 28, height: 28)
                    .background(Theme.accent, in: Circle())
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .help(note.text)
                    .accessibilityLabel(loc("Client's note \(index + 1): \(note.text)"))
                    .position(x: place.x * space.size.width, y: place.y * space.size.height)
            }
        }
    }
}

/// The client's pins over the photo beside the live view, while all of it shows.
struct ClientRemarks: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var zoom: ZoomState
    @ObservedObject var client: ClientReview

    var body: some View {
        if let photo = desk.current, !zoom.isZoomed, !desk.isComparing, desk.cropping == nil, !client[photo].notes.isEmpty {
            let turn = desk.marks.turn(of: photo.id)
            GeometryReader { space in
                let frame = BarSize.clear.place(desk.shape(of: photo), in: space.size)
                ClientPins(notes: client[photo].notes, turn: turn, crop: desk.crop(of: photo)).clipped().frame(width: frame.width, height: frame.height).position(x: frame.midX, y: frame.midY)
            }
        }
    }
}

// MARK: Panel

struct ClientPanel: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var client: ClientReview
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section("Second Display") {
                Toggle("Show client display", isOn: Binding(get: { client.isDisplaying }, set: { isOn in
                    client.display(isOn, open: openWindow)
                }))
                Group {
                    Picker("Shows", selection: choice(\.source)) { ForEach(ClientReview.Source.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
                        .pickerStyle(.segmented)
                    Toggle("File name", isOn: choice(\.showsNames))
                    Toggle("Crop preview", isOn: choice(\.showsCrop))
                    Toggle("Grid lines on the live view", isOn: choice(\.showsOverlays))
                }
                .disabled(!client.isDisplaying)
                .foregroundStyle(client.isDisplaying ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.soft.opacity(0.6)))
            }
            Section {
                PageShareRows(page: client.page, title: loc("Share on this network"), share: client.share)
                if let problem = client.problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert) }
                Picker("A heart gives", selection: choice(\.loveMark)) { ForEach(ClientReview.LoveMark.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
            } header: {
                Text("Phones and Tablets")
            } footer: {
                Text("Everyone with the code sees the photos of this shoot and can add hearts and notes, until you remove them here or turn this off. Everything is encrypted, and the photos stay on this Mac.")
                    .formFooter()
            }
            let said = model.desk.items.filter { client[$0] != ClientReview.Feedback() }
            if !said.isEmpty {
                Section("From the Client") {
                    ForEach(said.prefix(20)) { photo in
                        Button { model.desk.show(photo.id) } label: {
                            LabeledContent {
                                if client[photo].isLoved { Image(systemName: "heart.fill").accessibilityLabel("Loved") }
                            } label: {
                                Text(photo.name)
                                ForEach(Array(client[photo].notes.enumerated()), id: \.offset) { index, note in Text("\(index + 1). \(note.text)") }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.keyed(.plain))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .frame(maxHeight: 640)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Values kept with `AppStorage` in a model do not announce themselves.
    private func choice<Value>(_ path: ReferenceWritableKeyPath<ClientReview, Value>) -> Binding<Value> {
        Binding(get: { client[keyPath: path] }, set: { new in
            client.objectWillChange.send()
            client[keyPath: path] = new
        })
    }
}
