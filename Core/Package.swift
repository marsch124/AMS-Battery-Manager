// swift-tools-version:5.9
import PackageDescription

// The rules of AMS Battery Manager that need no battery hardware, so they can be tested in seconds.
let package = Package(
    name: "BatteryCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "BatteryCore", targets: ["BatteryCore"])],
    targets: [
        .target(name: "BatteryCore"),
        .testTarget(name: "BatteryCoreTests", dependencies: ["BatteryCore"]),
    ]
)
