// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [
    .library(name: "CanonPTP", targets: ["CanonPTP"])
]
var targets: [Target] = [
    .target(name: "Words"),
    .target(name: "Cameras", dependencies: ["Words"]),
    .target(name: "PTP", dependencies: ["Cameras"]),
    .target(name: "CanonPTP", dependencies: ["Cameras", "PTP"]),
    .target(name: "SonyPTP", dependencies: ["Cameras", "PTP"]),
    .target(name: "Wireless", dependencies: ["Cameras", "CanonPTP", "Words"]),
    // It works through every pixel. Unoptimized, that would hold up all other tests for minutes.
    .target(name: "LiveTools", dependencies: ["Cameras", "Words"], swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
    // The same goes for joining photos.
    .target(name: "Merging", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
    .target(name: "Looks", dependencies: ["Words"]),
    .target(name: "Trial"),
    .target(name: "Shoots", dependencies: ["Words"]),
    .target(name: "ClientPage", dependencies: ["Words"]),
    .target(name: "Shortcuts", dependencies: ["Words"]),
    .target(name: "Automation", swiftSettings: [.swiftLanguageMode(.v5)]),
    .target(name: "Manual", dependencies: ["Shortcuts", "Words"]),
    .target(name: "Ingest", dependencies: ["Cameras", "Words"]),
    .target(name: "Library", dependencies: ["Shoots", "Words"]),
    .target(name: "Assist", dependencies: ["Cameras", "Library", "Shoots", "Words"]),
    .target(name: "CommandBox", dependencies: ["Assist", "Cameras", "Manual", "Shoots", "Shortcuts", "Words"]),
    .target(name: "CameraSimulator", dependencies: ["CanonPTP", "SonyPTP", "Wireless"]),
    .testTarget(name: "WordsTests", dependencies: ["Words"]),
    .testTarget(name: "CanonPTPTests", dependencies: ["CanonPTP", "CameraSimulator"]),
    .testTarget(name: "SonyPTPTests", dependencies: ["SonyPTP", "CameraSimulator"]),
    .testTarget(name: "CamerasTests", dependencies: ["Cameras", "CanonPTP", "CameraSimulator"]),
    .testTarget(name: "WirelessTests", dependencies: ["Wireless", "CanonPTP", "CameraSimulator"]),
    .testTarget(name: "LiveToolsTests", dependencies: ["LiveTools"]),
    .testTarget(name: "MergingTests", dependencies: ["Merging"]),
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
        dependencies: ["Words", "Cameras", "PTP", "CanonPTP", "SonyPTP", "CameraSimulator", "LiveTools", "Merging", "Looks", "Shoots", "Ingest", "Library", "ClientPage", "Assist", "Shortcuts", "Manual", "Automation", "Wireless", "CommandBox", "Trial"],
        swiftSettings: [.swiftLanguageMode(.v5)]
    )
)
targets.append(.testTarget(name: "ClickstopTests", dependencies: ["Clickstop", "CanonPTP", "SonyPTP", "CameraSimulator", "Ingest", "Merging", "Looks", "Shoots", "Shortcuts", "Manual", "Automation", "Wireless", "CommandBox", "Trial"],
                           swiftSettings: [.swiftLanguageMode(.v5)]))
#endif

let package = Package(
    name: "Clickstop",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
