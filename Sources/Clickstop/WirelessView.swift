import AppKit
import SwiftUI
import Words

/// Finds cameras on the network, and says what to choose on them.
struct WirelessView: View {
    @ObservedObject var wireless: WirelessCameras
    @ViewState private var address = ""

    /// The names are those in the menus of an EOS R5.
    static let steps = [
        CameraSearch.Step(symbol: "cable.connector", title: loc("Unplug the USB cable"),
                          text: loc("While it is in, the camera cannot be controlled over Wi-Fi.")),
        CameraSearch.Step(symbol: "wifi", title: loc("Turn on the camera\u{2019}s Wi-Fi"),
                          text: loc("In its menu, open the wireless features. Under Wi-Fi settings, choose Enable.")),
        CameraSearch.Step(symbol: "laptopcomputer", title: loc("Choose “Remote control (EOS Utility)”"),
                          text: loc("It is under “Wi-Fi/Bluetooth connection”. Then choose “Add a device to connect to”.")),
        CameraSearch.Step(symbol: "network", title: loc("Put both on one network"),
                          text: loc("In a studio, choose “Switch network” and pick the Wi-Fi that this Mac uses. Elsewhere, join the network that the camera shows from the Mac\u{2019}s Wi-Fi menu.")),
        CameraSearch.Step(symbol: "checkmark.circle", title: loc("Choose OK until it waits for pairing"),
                          text: loc("The camera then appears here. It asks once whether to let this Mac in.")),
    ]

    private var isConnected: Bool { wireless.cameras.contains { $0.stage == .connected || $0.stage == .ending } }
    private var isAsking: Bool { wireless.cameras.contains { $0.stage == .asking } }

    private var title: String {
        if isAsking { return loc("Choose OK on the Camera") }
        return isConnected ? loc("Connected over Wi-Fi") : loc("Connect over Wi-Fi")
    }

    private var text: String {
        if isAsking { return loc("It asks once whether to connect to Clickstop. After that, it knows this Mac.") }
        return isConnected
            ? loc("Everything works as on the cable, only slower. Every photo also stays on the memory card.")
            : loc("For when a cable is in the way. The cable is faster and never out of reach.")
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi").font(.system(size: 40)).foregroundStyle(.secondary)
            Text(title).font(.title2.bold())
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            if wireless.isDenied { denied }
            cameras.padding(.top, 6)
            // While the camera asks, all steps before that are done.
            if !isConnected, !isAsking {
                ConnectionSteps(steps: Self.steps).padding(.top, 10)
                byAddress.padding(.top, 10)
            }
        }
        .padding(24)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { wireless.show(true) }
        .onDisappear { wireless.show(false) }
    }

    @ViewBuilder private var cameras: some View {
        VStack(spacing: 0) {
            if wireless.cameras.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("No camera is waiting on this network yet").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(12)
            }
            ForEach(wireless.cameras) { camera in
                if camera != wireless.cameras.first { Divider().padding(.leading, 48) }
                WirelessRow(camera: camera, wireless: wireless)
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private var denied: some View {
        VStack(spacing: 8) {
            Label("macOS does not let Clickstop look for cameras on this network. If the switch for Clickstop is already on, turn it off and on.",
                  systemImage: "exclamationmark.triangle")
                .foregroundStyle(Theme.alert).fixedSize(horizontal: false, vertical: true)
            Button("Open Privacy Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
            }
        }
        .frame(maxWidth: 420)
    }

    private var byAddress: some View {
        DisclosureGroup("The camera does not appear") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Some networks keep devices from finding each other. The camera shows its IP address under Wi-Fi settings, or use the camera\u{2019}s own network instead.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("IP address", text: $address, prompt: Text("192.168.1.20")).labelsHidden().textFieldStyle(.roundedBorder)
                        .onSubmit(connect)
                    Button("Connect", action: connect).disabled(address.isEmpty || wireless.isTryingAddress)
                    if wireless.isTryingAddress { ProgressView().controlSize(.small) }
                }
                if let problem = wireless.addressProblem {
                    Text(problem).font(.callout).foregroundStyle(Theme.alert).fixedSize(horizontal: false, vertical: true)
                }
            }
            // The group cuts off what reaches its edge, such as the frame of the field.
            .padding([.horizontal, .bottom], 2)
            .padding(.top, 8)
        }
        .frame(width: 420, alignment: .leading)
    }

    private func connect() { wireless.connect(toHost: address) }
}

private struct WirelessRow: View {
    let camera: WirelessCameras.Camera
    let wireless: WirelessCameras

    private var text: String {
        switch camera.stage {
        case .ready: loc("Ready to connect")
        case .calling: loc("Connecting…")
        case .asking: loc("Waiting for OK on the camera")
        case .connected: loc("Connected")
        case .ending: loc("Copying the last photos, then it disconnects")
        case .away: wireless.isResting(camera.id) ? loc("Not in reach") : loc("Not in reach. It connects by itself when it waits for this Mac.")
        case .waitsForPhone: loc("Set up for a phone. Choose “Remote control (EOS Utility)” on it.")
        case .failed(let reason, _): reason
        }
    }

    private var isWorking: Bool { [.calling, .asking, .ending].contains(camera.stage) }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "camera").font(.system(size: 17)).foregroundStyle(camera.stage == .connected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(camera.name).fontWeight(.medium)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if isWorking { ProgressView().controlSize(.small) }
            switch camera.stage {
            case .ready: Button("Connect") { wireless.connect(camera.id) }.buttonStyle(.keyed(.borderedProminent))
            case .failed: Button("Try Again") { wireless.connect(camera.id) }
            case .calling, .asking: Button("Cancel") { wireless.disconnect(camera.id) }
            case .connected: Button("Disconnect") { wireless.disconnect(camera.id) }
            case .away: Button("Forget") { wireless.forget(camera.id) }.help("Clickstop no longer looks for this camera")
            case .waitsForPhone, .ending: EmptyView()
            }
        }
        .padding(12)
        .contextMenu { if wireless.isKnown(camera.id) { Button("Forget This Camera") { wireless.forget(camera.id) } } }
        .accessibilityElement(children: .contain)
    }
}
