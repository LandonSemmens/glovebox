// swift-tools-version:5.9
// Pure drive-tracking logic, compiled into the app by XcodeGen and unit tested by `swift test` in CI.
import PackageDescription

let package = Package(
    name: "GloveboxCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "GloveboxCore", path: "GloveboxCore"),
        .testTarget(name: "GloveboxCoreTests", dependencies: ["GloveboxCore"], path: "Tests/GloveboxCoreTests"),
    ]
)
