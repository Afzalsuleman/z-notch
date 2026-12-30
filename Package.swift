// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ZNotch",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic, no UI: everything here is unit tested.
        .target(name: "ZNotchCore"),
        // The menu bar / notch app.
        .executableTarget(name: "ZNotch", dependencies: ["ZNotchCore"]),
        .testTarget(name: "ZNotchCoreTests", dependencies: ["ZNotchCore"]),
    ]
)
