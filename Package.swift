// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [
    .library(name: "CanonPTP", targets: ["CanonPTP"])
]
var targets: [Target] = [
    .target(name: "Cameras"),
    .target(name: "PTP", dependencies: ["Cameras"]),
    .target(name: "CanonPTP", dependencies: ["Cameras", "PTP"]),
    .target(name: "SonyPTP", dependencies: ["Cameras", "PTP"]),
    .target(name: "Wireless", dependencies: ["Cameras", "CanonPTP"]),
    // It works through every pixel. Unoptimized, that would hold up all other tests for minutes.
    .target(name: "LiveTools", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
    .target(name: "Looks"),
    .target(name: "Trial"),
    .target(name: "Shoots"),
    .target(name: "ClientPage"),
    .target(name: "Shortcuts"),
    .target(name: "Automation", swiftSettings: [.swiftLanguageMode(.v5)]),
    .target(name: "Manual", dependencies: ["Shortcuts"]),
    .target(name: "Ingest", dependencies: ["Cameras"]),
    .target(name: "Library", dependencies: ["Shoots"]),
    .target(name: "Assist", dependencies: ["Cameras", "Library", "Shoots"]),
    .target(name: "CommandBox", dependencies: ["Assist", "Cameras", "Manual", "Shoots", "Shortcuts"]),
    .target(name: "CameraSimulator", dependencies: ["CanonPTP", "SonyPTP", "Wireless"]),
    .testTarget(name: "CanonPTPTests", dependencies: ["CanonPTP", "CameraSimulator"]),
    .testTarget(name: "SonyPTPTests", dependencies: ["SonyPTP", "CameraSimulator"]),
    .testTarget(name: "CamerasTests", dependencies: ["Cameras", "CanonPTP", "CameraSimulator"]),
    .testTarget(name: "WirelessTests", dependencies: ["Wireless", "CanonPTP", "CameraSimulator"]),
    .testTarget(name: "LiveToolsTests", dependencies: ["LiveTools"]),
    .testTarget(name: "LooksTests", dependencies: ["Looks"]),
    .testTarget(name: "TrialTests", dependencies: ["Trial"]),
    .testTarget(name: "ClientPageTests", dependencies: ["ClientPage"]),
    .testTarget(name: "ShortcutsTests", dependencies: ["Shortcuts"]),
    .testTarget(name: "AutomationTests", dependencies: ["Automation"]),
    .testTarget(name: "ManualTests", dependencies: ["Manual", "Shortcuts"]),
    .testTarget(name: "ShootsTests", dependencies: ["Shoots"]),
    .testTarget(name: "LibraryTests", dependencies: ["Library", "Shoots"]),
    .testTarget(name: "AssistTests", dependencies: ["Assist", "Cameras", "Library", "Shoots"]),
    .testTarget(name: "CommandBoxTests", dependencies: ["CommandBox", "Assist", "Cameras", "Shoots", "Shortcuts"]),
    .testTarget(name: "IngestTests", dependencies: ["Ingest", "CanonPTP", "CameraSimulator"]),
]

// The app needs SwiftUI and ImageCaptureCore. The camera protocol does not,
// so it also builds and tests on Linux.
#if os(macOS)
products.append(.executable(name: "Clickstop", targets: ["Clickstop"]))
targets.append(
    .executableTarget(
        name: "Clickstop",
        dependencies: ["Cameras", "PTP", "CanonPTP", "SonyPTP", "CameraSimulator", "LiveTools", "Looks", "Shoots", "Ingest", "Library", "ClientPage", "Assist", "Shortcuts", "Manual", "Automation", "Wireless", "CommandBox", "Trial"],
        swiftSettings: [.swiftLanguageMode(.v5)]
    )
)
targets.append(.testTarget(name: "ClickstopTests", dependencies: ["Clickstop", "CanonPTP", "SonyPTP", "CameraSimulator", "Ingest", "Looks", "Shoots", "Shortcuts", "Manual", "Automation", "Wireless", "CommandBox", "Trial"],
                           swiftSettings: [.swiftLanguageMode(.v5)]))
#endif

let package = Package(
    name: "Clickstop",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
