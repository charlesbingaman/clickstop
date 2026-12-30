import AppKit
import Manual
import SwiftUI
import Words

/// Why there is no connection, as far as the Mac can tell.
enum CameraSearch: Equatable {
    /// No camera on USB. The cable, the camera or its settings are the reason.
    case unseen
    /// It was plugged in a moment ago.
    case opening(String)
    /// The camera is on USB, but does not let the app in.
    case blocked(String, apps: [String])
    /// The camera is on USB, but macOS keeps it from the app. It asks once for the camera's card, and tells the app nothing about the answer.
    case withheld(String)
    /// There is a disk of a maker whose cameras are one until they are set to be controlled.
    case disk

    /// - Parameters:
    ///   - seconds: how long the camera has been on USB without a connection.
    ///   - isAnnounced: whether macOS has told the app about it.
    init(camera: String?, seconds: TimeInterval, isDisk: Bool = false, isAnnounced: Bool = true, apps: @autoclosure () -> [String]) {
        if let camera, !isAnnounced, seconds >= 5 { self = .withheld(camera) } else if camera == nil, isDisk { self = .disk } else if let camera { self = seconds < 12 ? .opening(camera) : .blocked(camera, apps: apps()) } else { self = .unseen }
    }

    struct Step: Identifiable, Equatable {
        let symbol: String
        let title: String
        let text: String
        var id: String { title }
    }

    var isWithheld: Bool { if case .withheld = self { true } else { false } }

    var steps: [Step] {
        let usbSetting = Step(symbol: "gearshape", title: loc("Check the camera's USB setting"),
                              text: CameraBrand.all.map { "\($0.name): \($0.setup)" }.joined(separator: "\n"))
        switch self {
        case .opening: return []
        case .disk:
            return [
                Step(symbol: "gearshape", title: loc("Open the Setup menu on the camera"), text: CameraBrand.sony.setup),
                Step(symbol: "cable.connector", title: loc("Unplug the cable and plug it in again"), text: loc("The camera changes over only then.")),
                Step(symbol: "sdcard", title: loc("To copy photos from its card instead"), text: loc("Leave the setting as it is, and choose File > Import Photos.")),
            ]
        case .unseen:
            return [
                Step(symbol: "power", title: loc("Wake the camera"),
                     text: loc("Turn it on and press the shutter button halfway. On an R5 C, turn the switch to PHOTO.")),
                Step(symbol: "cable.connector", title: loc("Use a cable that carries data"),
                     text: loc("Some USB-C cables only charge. The one that came with the camera works.")),
                Step(symbol: "laptopcomputer", title: loc("Plug it into the Mac itself"),
                     text: loc("Leave out hubs, docks and adapters. If the Mac asks whether to allow the accessory, choose Allow.")),
                Step(symbol: "wifi.slash", title: loc("Turn off Wi-Fi on the camera"), text: loc("While it is on, some EOS cameras ignore the cable.")),
                usbSetting,
            ]
        case .withheld:
            return [
                Step(symbol: "sdcard", title: loc("If macOS asks about a removable volume, choose Allow"),
                     text: loc("That is the card in the camera. Without it, macOS does not let any app control the camera.")),
                Step(symbol: "switch.2", title: loc("If you have already answered"),
                     text: loc("Open the privacy settings, turn on Removable Volumes under Clickstop, and open Clickstop again.")),
                Step(symbol: "power", title: loc("Turn the camera off and on"), text: loc("Wait a few seconds in between.")),
            ]
        case .blocked(_, let apps):
            return apps.map {
                Step(symbol: "xmark.app", title: loc("Quit \($0)"), text: loc("Only one app at a time can control the camera. This one may be holding it."))
            } + [
                Step(symbol: "power", title: loc("Turn the camera off and on"), text: loc("Wait a few seconds in between.")),
                usbSetting,
            ]
        }
    }

    /// Apps that take hold of a camera, as the Mac shows their names.
    static func holds(camera app: String) -> Bool {
        // Many other names have "Photos" in them.
        app == "Photos" || ["EOS Utility", "EOS Webcam Utility", "Digital Photo Professional", "Capture One", "Image Capture", "Lightroom", "DSLR Assistant",
         "Smart Shooter", "Cascable", "Imaging Edge", "Remote Camera Control", "Camera Live", "Sofortbild", "darktable", "digiKam", "Entangle", "gPhoto"].contains { app.localizedCaseInsensitiveContains($0) }
    }
}

/// Looks for the camera on USB for as long as one is missing.
@MainActor
final class ConnectionWatch: ObservableObject {
    @Published private(set) var search = CameraSearch.unseen
    /// Whether it has been missing long enough for help to be of use.
    @Published private(set) var isLate = false
    private var seen: (camera: String, since: Date)?

    /// - Parameter isAnnounced: whether macOS has told the app about any camera.
    func run(isAnnounced: @escaping () -> Bool) async {
        let began = Date()
        (seen, isLate) = (nil, false)
        while !Task.isCancelled {
            look(isAnnounced: isAnnounced())
            if !isLate, Date().timeIntervalSince(began) > 8 { isLate = true }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func look(isAnnounced: Bool) {
        let camera = CameraBrand.all.lazy.compactMap { brand in USBLink.camera(from: brand).map { $0.product ?? loc("\(brand.name) camera") } }.first
        if camera != seen?.camera { seen = camera.map { ($0, Date()) } }
        let isDisk = camera == nil && CameraBrand.all.contains(where: USBLink.hasDisk)
        let new = CameraSearch(camera: camera, seconds: seen.map { Date().timeIntervalSince($0.since) } ?? 0, isDisk: isDisk, isAnnounced: isAnnounced, apps: Self.apps)
        if new != search { search = new }
    }

    private static var apps: [String] {
        let own = NSRunningApplication.current
        var names: [String] = []
        for app in NSWorkspace.shared.runningApplications where app != own {
            let isCopy = own.bundleIdentifier != nil && app.bundleIdentifier == own.bundleIdentifier
            guard let name = isCopy ? loc("the other copy of Clickstop") : app.localizedName, isCopy || CameraSearch.holds(camera: name) else { continue }
            if !names.contains(name) { names.append(name) }
        }
        return names
    }
}

/// In place of the live view while no camera is connected.
struct ConnectionHelp: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var help: HelpDesk
    @ObservedObject var wireless: WirelessCameras
    @ObservedObject var purchases: Purchases
    /// Whether the controls that show are the ones for what someone shoots.
    let isSimple: Bool
    @StateObject private var watch = ConnectionWatch()
    /// Stays while this is on screen, so that the answer can be changed.
    @ViewState private var asksUse: Bool
    @Environment(\.openWindow) private var openWindow

    init(model: ShootingModel, help: HelpDesk, isSimple: Bool = false) {
        (self.model, self.help, self.isSimple, wireless) = (model, help, isSimple, model.wireless)
        purchases = model.purchases
        _asksUse = ViewState(initialValue: help.use == nil)
    }

    private static func openPrivacy() {
        guard let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") else { return }
        NSWorkspace.shared.open(page)
    }

    private var title: String {
        if wireless.isConnecting { return loc("Connecting over Wi-Fi") }
        return switch watch.search {
        case .unseen: loc("Connect a Camera")
        case .opening(let camera): loc("Opening \(camera)")
        case .blocked(let camera, _): loc("\(camera) Isn\u{2019}t Responding")
        case .withheld: loc("Allow Access to the Camera")
        case .disk: loc("Set the Camera to PC Remote")
        }
    }

    private var text: String {
        if wireless.isConnecting { return model.status }
        return switch watch.search {
        case .blocked: loc("The Mac sees the camera, but Clickstop cannot get through to it.")
        case .withheld(let camera): loc("The Mac sees \(camera), but macOS has not let Clickstop use it yet.")
        case .disk: loc("A Sony device is connected as a disk. If it is your camera, it first has to be set to be controlled by a computer.")
        default: model.status
        }
    }

    var body: some View {
        // In a low window the steps can be scrolled to.
        ViewThatFits(in: .vertical) {
            whole
            ScrollView { whole }
        }
        .task { await watch.run { model.isCameraAnnounced } }
    }

    /// Before the trial, first the camera: the question comes once there is something to try. After it, there is no use in looking for one.
    private var isOffering: Bool {
        if case .ended = purchases.stage { return true }
        return model.heldCamera != nil && !purchases.isOpen
    }

    @ViewBuilder private var whole: some View {
        if isOffering { OfferView(purchases: purchases, camera: model.heldCamera) } else { content }
    }

    private var content: some View {
        VStack(spacing: 14) {
            Image(systemName: wireless.isConnecting ? "wifi" : "cable.connector").font(.system(size: 40)).foregroundStyle(.secondary)
            Text(title).font(.title2.bold())
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            if watch.isLate || watch.search == .disk || watch.search.isWithheld, !watch.search.steps.isEmpty, !wireless.isConnecting {
                ConnectionSteps(steps: watch.search.steps).padding(.top, 10)
                if watch.search.isWithheld { Button("Open Privacy Settings", action: Self.openPrivacy).controlSize(.large) }
                if case .blocked = watch.search { Button("Try Again", action: model.lookAgain).controlSize(.large) }
            }
            if watch.search == .unseen || wireless.isConnecting {
                Button(wireless.isConnecting ? loc("Show Details") : loc("Connect over Wi-Fi…")) { openWindow(id: WirelessCameras.window) }.controlSize(.large).padding(.top, 10)
            }
            if asksUse, !wireless.isConnecting { useQuestion.padding(.top, 18) }
            // Someone who has taken it knows where to find it again: in the Help menu.
            if help.learned.isEmpty, !help.tour.isRunning {
                Button("Take the Tour") { help.show(.start) }.controlSize(.large).padding(.top, 10)
                Text("It works without a camera too.").font(.callout).foregroundStyle(.secondary)
            }
            TrialNote(purchases: purchases).padding(.top, 10)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

extension ConnectionHelp {
    /// Something to do while the cable is looked for.
    private var useQuestion: some View {
        VStack(spacing: 10) {
            Text("What do you mostly shoot?").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(MainUse.allCases) { use in UseButton(use: use, isChosen: help.use == use) { help.use = use } }
            }
            Text(isSimple ? loc("You start with the few controls that it needs. View > All Controls brings the rest.") : loc("The tour and the tips in Help follow it."))
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: 520)
        .accessibilityElement(children: .contain)
    }
}

struct ConnectionSteps: View {
    let steps: [CameraSearch.Step]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(steps) { step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: step.symbol).font(.system(size: 15)).foregroundStyle(.tint).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).fontWeight(.medium)
                        Text(step.text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(width: 420, alignment: .leading)
    }
}
