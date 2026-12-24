// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [
    .library(name: "CanonPTP", targets: ["CanonPTP"])
]
var targets: [Target] = [
    .target(name: "CanonPTP"),
    .target(name: "LiveTools"),
    .target(name: "CameraSimulator", dependencies: ["CanonPTP"]),
    .testTarget(name: "CanonPTPTests", dependencies: ["CanonPTP", "CameraSimulator"]),
    .testTarget(name: "LiveToolsTests", dependencies: ["LiveTools"]),
]

// The app needs SwiftUI and ImageCaptureCore. The camera protocol does not,
// so it also builds and tests on Linux.
#if os(macOS)
products.append(.executable(name: "OpenTether", targets: ["OpenTether"]))
targets.append(
    .executableTarget(
        name: "OpenTether",
        dependencies: ["CanonPTP", "CameraSimulator", "LiveTools"],
        swiftSettings: [.swiftLanguageMode(.v5)]
    )
)
#endif

let package = Package(
    name: "OpenTether",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
