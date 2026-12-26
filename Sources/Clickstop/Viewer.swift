import Cameras
import LiveTools
import Shortcuts
import SwiftUI

/// The live view, or a photo being looked at, with the chosen assistants on top.
struct Viewer: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings

    @ObservedObject private var desk: PhotoDesk
    @ObservedObject private var focus: FocusControl
    @ObservedObject private var neutral: NeutralPicker
    @ObservedObject private var client: ClientReview
    @ObservedObject private var codes: CodeReader
    @ObservedObject private var copies: SecondCopies
    @ObservedObject private var shoots: ShootBook

    @ViewState private var isDropping = false

    init(model: ShootingModel, settings: ScreenSettings) {
        self.model = model
        self.settings = settings
        desk = model.desk
        focus = model.focus
        neutral = model.neutral
        client = model.client
        codes = model.codes
        copies = model.copies
        shoots = model.shoots
    }

    private var choices: ScreenChoices { settings.choices }
    private var hasReadouts: Bool { !settings.isEditingLines && !focus.isOpen && desk.current == nil && glance == nil }
    /// The photo that was just taken, for two seconds. Not where the live view is needed for lining something up.
    private var glance: CGImage? {
        !settings.isEditingLines && !settings.isPlacingPoint && !choices.showsLastPhoto && desk.current == nil ? model.glance : nil
    }

    var body: some View {
        ZStack {
            if desk.current != nil { Theme.photoGround } else if model.hasFrame || model.lastFrame != nil { Theme.liveGround } else { Theme.panel }
            picture
            if let glance { GlanceView(photo: glance, open: model.openGlance) }
            if isDropping { dropMark }
            if model.isShooting { Color.black.opacity(0.35).allowsHitTesting(false) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelCorner))
        // Where other apps for photos have it: a right click beside the picture.
        .contextMenu { SurroundItems(looks: settings.looks, place: .shooting) }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            do { try settings.overlay(url) } catch { model.report("The picture could not be used. \(error.localizedDescription)") }
            return true
        } isTargeted: { isDropping = $0 }
        .overlay {
            if hasReadouts, model.hasFrame { GeometryReader { Readouts(model: model, settings: settings, room: $0.size) } }
        }
        .onChange(of: hasReadouts && choices.showsHistogram ? LiveScopes(choices: choices.scopes, crop: choices.overlaySet.crop.ratio) : nil, initial: true) { _, new in
            model.scopes = new
        }
        .overlay(alignment: .bottom) {
            if settings.isEditingLines, !model.isZoomed, desk.current == nil {
                GuideBar(settings: settings).padding(16)
            } else if focus.isOpen, model.hasFrame, desk.current == nil {
                FocusBar(model: model, focus: focus).padding(16)
            }
        }
        .overlay {
            if model.isConnected, !settings.isEditingLines, desk.current == nil, glance == nil { LiveBar(model: model, settings: settings) }
        }
        .overlay(alignment: .bottomTrailing) { CopyStatus(copier: model.library.copier) }
        .overlay(alignment: .topLeading) {
            // Where the way back is in every window.
            if desk.current != nil {
                Button(action: model.closeReview) {
                    HStack(spacing: 8) {
                        Label("Back to Live View", systemImage: "camera.viewfinder")
                        if let shortcut = settings.keys.switchKey(isBack: true) { KeyCaps(shortcut: shortcut).accessibilityHidden(true) }
                    }
                        .font(Theme.text(13, .medium))
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .contentShape(Capsule())
                        .floatingGlass(in: Capsule(), isInteractive: true)
                }
                .buttonStyle(.plain)
                .padding(16)
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 10) {
                if let left = model.finishing {
                    strip(left > 1 ? "Saving the Last \(left) Photos" : "Saving the Last Photo", "Clickstop quits as soon as \(left > 1 ? "they are" : "it is") on the Mac.", "square.and.arrow.down", Theme.ink)
                } else if !model.isConnected, !model.isSwitchingCamera, model.lastFrame != nil, desk.current == nil {
                    strip("Camera Disconnected", model.status, model.isWireless ? "wifi.slash" : "cable.connector.slash", Theme.alert)
                } else if model.isSilent, model.isConnected {
                    strip("Weak Wi-Fi", "The camera has not answered for a moment. Bring it and the Mac closer together.", "wifi.exclamationmark", Theme.alert)
                } else if model.collecting > 0 {
                    strip(model.collecting == 1 ? "Copying 1 Photo" : "Copying \(model.collecting) Photos",
                          "Taken while the \(model.isWireless ? "camera was out of reach" : "cable was out"). They go into \(shoots.current?.setTitle ?? "the photo folder").", "square.and.arrow.down", Theme.ink)
                }
                if model.camera.isRecording { recording }
                LiveRecording(recorder: model.recorder, stop: model.toggleLiveRecording)
                if let movie = model.moviePart {
                    strip("Copying \(movie.name)", "\(movie.percent)%. Photos go first.", "film", Theme.ink)
                }
                if codes.isOn, model.hasFrame, desk.current == nil { codeHint }
                if let problem = model.problem { notice(problem) } else if !model.notCopied.isEmpty { onlyOnCard }
                if neutral.isPicking || neutral.isWorking { neutralHint }
            }
            .padding(16)
            // Below the photo's name, also where it takes two rows.
            .padding(.top, desk.current == nil ? 0 : 106)
        }
    }

    /// Where a measuring point goes, while one is being placed.
    private var placePoint: ((CGPoint) -> Void)? {
        settings.isPlacingPoint && hasReadouts && choices.showsHistogram && !model.isZoomed ? { settings.placePoint(at: $0) } : nil
    }

    @ViewBuilder private var dropMark: some View {
        RoundedRectangle(cornerRadius: Theme.panelCorner).strokeBorder(.tint, lineWidth: 4).allowsHitTesting(false)
    }

    /// How things stand, for as long as they do.
    private func strip(_ title: String, _ text: String, _ symbol: String, _ color: Tone) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.text(13, .semibold))
                Text(text).font(Theme.text(12)).foregroundStyle(Theme.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .frame(maxWidth: 480)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private var recording: some View {
        HStack(spacing: 12) {
            Circle().fill(.red).frame(width: 12, height: 12)
            if let since = model.recordingSince { Text(since, style: .timer).monospacedDigit() } else { Text("Recording") }
            Button("Stop", action: model.toggleMovie).buttonStyle(.borderless).disabled(model.isSwitchingMovie)
        }
        .font(Theme.text(13))
        .padding(.horizontal, 16).frame(height: 44)
        .floatingGlass(in: Capsule())
        .accessibilityElement(children: .contain)
    }

    private var codeHint: some View {
        HStack(spacing: 12) {
            Image(systemName: "barcode.viewfinder")
            Text(codes.last.map { "The set is now \($0)" } ?? "Hold a barcode or QR code in the picture").lineLimit(1).truncationMode(.middle)
            Button("Done") { codes.isOn = false }.buttonStyle(.borderless)
        }
        .font(Theme.text(13))
        .padding(.horizontal, 16).frame(height: 44)
        .floatingGlass(in: Capsule())
    }

    private var neutralHint: some View {
        HStack(spacing: 12) {
            if neutral.isWorking { ProgressView().controlSize(.small) } else { Image(systemName: "eyedropper") }
            Text(neutral.isWorking ? "Setting the color temperature" : "Tap something gray or white in the picture")
            if neutral.isPicking { Button("Cancel") { neutral.isPicking = false }.buttonStyle(.borderless) }
        }
        .font(Theme.text(13))
        .padding(.horizontal, 16).frame(height: 44)
        .floatingGlass(in: Capsule())
    }

    /// Something went wrong that needs no answer, so it does not stop the work as an alert would.
    private var onlyOnCard: some View {
        let names = model.notCopied.map(\.name), isHere = model.notCopied.contains(where: \.isOnlyHere)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isHere ? "exclamationmark.triangle.fill" : "sdcard.fill").foregroundStyle(Theme.alert)
                VStack(alignment: .leading, spacing: 2) {
                    Text((names.count == 1 ? "1 File Is " : "\(names.count) Files Are ") + (isHere ? "Not Saved Yet" : "Only on the Memory Card")).fontWeight(.semibold)
                    Text(names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more" : "") + ". "
                        + (isHere ? "The camera did not keep a copy. Save before you quit." : "Copy \(names.count == 1 ? "it" : "them") before you format the card."))
                        .foregroundStyle(Theme.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isHere {
                    Button("Close", systemImage: "xmark", action: model.dismissNotCopied)
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            HStack {
                if !isHere { Button("Import…") { model.importer.isOpen = true } }
                if model.canCopyAgain { copyAgain }
            }
            .controlSize(.large).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(Theme.text(13))
        .padding(16)
        .frame(maxWidth: 440)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }

    private var copyAgain: some View {
        Button("Try Again", action: model.copyAgain).buttonStyle(.borderedProminent)
            .help("Copy again, into the shoot they were taken for")
    }

    private func notice(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.alert)
                Text(problem).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Button("Close", systemImage: "xmark", action: model.dismissProblem)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            if model.canSkipFocus {
                Button("Take It Without Focusing") { model.takePhoto(autofocus: false) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else if model.isAboutCopy, model.canCopyAgain {
                copyAgain.controlSize(.large).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(Theme.text(13))
        .padding(16)
        .frame(maxWidth: 440)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var picture: some View {
        if desk.current != nil {
            // Room for the button that leads back.
            PhotoStage(desk: desk, marks: model.marks, settings: settings, place: .shooting, cornerRoom: 52,
                       note: desk.current.map { copies.hasBoth($0.record.files) } == true ? "in 2 places" : nil)
                .overlay { ClientRemarks(desk: desk, zoom: desk.zoom, client: client) }
        } else if model.hasFrame {
            LiveFrame(live: model.live)
                .overlay { LiveTouch(model: model, focus: model.focus, neutral: model.neutral, showsFrames: choices.showsFocus, onPlace: placePoint) }
                .overlay {
                    // It belongs to the whole picture, as the lines do.
                    if choices.showsLastPhoto, !model.isZoomed {
                        PictureDrawing(choice: choices.picture, lastPhoto: model.lastPhotoImage, picture: settings.picture)
                    }
                }
                .scaleEffect(x: choices.isMirrored ? -1 : 1)
                .overlay {
                    // The lines belong to the whole picture, so they mean nothing in a magnified part.
                    if model.isZoomed {
                        EmptyView()
                    } else {
                        if choices.showsGuides {
                            OverlayDrawing(overlays: choices.overlaySet.overlays.filter { !settings.isEditingLines || $0.kind != .lines })
                        }
                        CropDrawing(crop: choices.overlaySet.crop)
                        if settings.isEditingLines { GuideEditor(settings: settings) }
                        if hasReadouts, choices.showsHistogram { LiveMeterMarks(settings: settings, live: model.live) }
                    }
                }
        } else if let last = model.lastFrame {
            // The picture that was there, plainly not a live one.
            Image(decorative: last, scale: 1).resizable().scaledToFit()
                .scaleEffect(x: choices.isMirrored ? -1 : 1)
                .saturation(0).opacity(0.35)
        } else if model.isSwitchingCamera {
            ContentUnavailableView("Changing Cameras", systemImage: "arrow.triangle.2.circlepath.camera", description: Text(model.status))
        } else if model.isConnected, let fault = model.liveViewFault {
            ContentUnavailableView("No Live View", systemImage: "video.slash", description: Text(fault))
        } else if model.isConnected {
            ContentUnavailableView("Starting Live View", systemImage: "camera.viewfinder", description: Text(model.status))
        } else {
            ConnectionHelp(model: model, help: settings.help, isSimple: !choices.showsAllControls)
        }
    }
}

/// The photo that was just taken, over the live view, which goes on below it.
private struct GlanceView: View {
    let photo: CGImage
    let open: () -> Void
    @Environment(\.keys) private var keys

    var body: some View {
        Button(action: open) {
            ZStack {
                Theme.photoGround
                Image(decorative: photo, scale: 1).resizable().scaledToFit()
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 8) {
                    // Nobody should take it for the live view.
                    Text("New Photo").fontWeight(.semibold)
                    if let shortcut = keys.switchKey(isBack: false) {
                        KeyCaps(shortcut: shortcut)
                        Text("keeps it open")
                    } else {
                        Text("Click to keep it open")
                    }
                }
                .font(Theme.text(13))
                .padding(.horizontal, 16).frame(height: 44)
                .floatingGlass(in: Capsule())
                .padding(16)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New photo")
        .accessibilityHint("Keeps it open")
    }
}

/// Says that the live view goes into a file.
private struct LiveRecording: View {
    @ObservedObject var recorder: LiveRecorder
    let stop: () -> Void

    var body: some View {
        if let since = recorder.since {
            HStack(spacing: 12) {
                Circle().fill(.red).frame(width: 12, height: 12)
                Text("Live View")
                Text(since, style: .timer).monospacedDigit()
                Button("Stop", action: stop).buttonStyle(.borderless)
            }
            .font(Theme.text(13))
            .padding(.horizontal, 16).frame(height: 44)
            .floatingGlass(in: Capsule())
            .accessibilityElement(children: .contain)
        }
    }
}

/// Only this view and the histogram are drawn again for each frame.
private struct LiveFrame: View {
    @ObservedObject var live: LivePicture

    var body: some View {
        if let frame = live.frame {
            Image(decorative: frame, scale: 1).resizable().scaledToFit()
        }
    }
}

/// The histogram, and what is only read. They float over the picture on a standard material and not on glass.
struct Readouts: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    let room: CGSize

    /// The room on each side of an upright picture. Nil for a picture that takes the whole width.
    static func margin(of picture: CGSize, in room: CGSize) -> CGFloat? {
        picture.height > picture.width ? max((room.width - room.height * picture.width / picture.height) / 2, 0) : nil
    }

    /// Whether they would lie on the buttons in the top right corner: one that is large, or many in a low window.
    private func reachesButtons(_ isStacked: Bool) -> Bool {
        let choices = settings.choices
        guard !(choices.showsHistogram && choices.showsScopeDetails) else { return true }
        let heights: [CGFloat] = [choices.showsExposure ? (isStacked ? 290 : 212) : 0, choices.showsHistogram ? 184 : 0, choices.tools.falseColor ? 152 : 0]
        let height = isStacked ? heights.reduce(0) { $0 + $1 + 12 } : heights.max() ?? 0
        return height + BarSize.height(extras: 2) + 2 * BarSize.margin + 8 > room.height
    }

    var body: some View {
        let choices = settings.choices, corner = choices.histogramCorner
        // Beside an upright picture they stand on top of each other, so that they cover little or nothing of it.
        let margin = model.frame.flatMap { Self.margin(of: CGSize(width: $0.width, height: $0.height), in: room) }
        let isStacked = margin != nil
        let arrangement = isStacked ? AnyLayout(VStackLayout(alignment: corner == .bottomRight ? .trailing : .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: corner == .topLeft ? .top : .bottom, spacing: 12))
        arrangement {
            if choices.showsExposure {
                // In a low window beside an upright picture there is no room for all of it above the histogram.
                LiveInfo(model: model, width: LiveScopePanel.width(beside: margin), hasRows: !isStacked || !choices.showsHistogram || room.height > 700)
            }
            if choices.showsHistogram { LiveScopePanel(model: model, settings: settings, room: room, margin: margin) }
            if choices.tools.falseColor {
                // Three beside each other are too wide for a small window.
                let isTall = isStacked || (choices.showsExposure && choices.showsHistogram)
                let legend = isTall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 14))
                legend {
                    ForEach(FalseColor.legend, id: \.name) { entry in
                        HStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: Theme.notch)
                                .fill(Color(red: Double(entry.color.0) / 255, green: Double(entry.color.1) / 255,
                                            blue: Double(entry.color.2) / 255))
                                .frame(width: 14, height: 14)
                            Text(entry.name).font(Theme.text(12)).fixedSize()
                        }
                    }
                }
                .padding(12)
                .captionGround(in: RoundedRectangle(cornerRadius: 14))
                .allowsHitTesting(false)
            }
        }
        .padding(16)
        .padding(.trailing, corner == .bottomRight && reachesButtons(isStacked) ? BarSize.room - 16 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
        .coordinateSpace(name: LiveScopePanel.space)
    }
}

/// What the camera is set to, as photo info says it of a photo. The exposure is large, to be read from across the room.
private struct LiveInfo: View {
    @ObservedObject var model: ShootingModel
    let width: CGFloat
    let hasRows: Bool

    private func name(_ setting: CameraSetting) -> String? { model.inUse(setting).map(\.name) }

    private var exposure: [String] { [name(.shutterSpeed), name(.aperture), name(.iso).map { "ISO \($0)" }].compactMap { $0 } }

    private var lines: [(name: String, value: String)] {
        let balance = name(.whiteBalance).map { $0 == "Kelvin" ? name(.kelvin) ?? $0 : $0 }
        let all: [(String, String?)] = [
            ("Files", name(.quality)), ("White balance", balance), ("Focus", name(.focusMode)), ("Drive", name(.drive)),
            ("Battery", model.camera.battery.map { "About \($0)%" }), ("Card", model.camera.photosLeft.map { "\($0.formatted()) left" } ?? (model.camera.keepsPhotosOnCard ? nil : "Not used")),
            ("Next photo", model.nextName),
        ]
        return all.compactMap { name, value in value.map { (name, $0) } }
    }

    var body: some View {
        let isNarrow = width < 250
        VStack(alignment: .leading, spacing: 6) {
            if !exposure.isEmpty {
                Text(exposure.joined(separator: isNarrow ? "\n" : "   ")).font(Theme.display(28)).monospacedDigit()
                    .lineLimit(isNarrow ? 3 : 1).minimumScaleFactor(0.6)
            }
            if hasRows { ForEach(lines, id: \.name) { InfoRow(name: $0.name, value: $0.value, width: 84, quiet: Theme.ink.opacity(0.85)) } }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(width: width, alignment: .leading)
        .captionGround(in: RoundedRectangle(cornerRadius: 14))
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Info about the live view")
    }
}

private extension ScreenChoices.Corner {
    var alignment: Alignment {
        switch self {
        case .topLeft: .topLeading
        case .bottomLeft: .bottomLeading
        case .bottomRight: .bottomTrailing
        }
    }
}
