// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Skyglide",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Skyglide", path: "Sources/Skyglide"),
        .testTarget(name: "SkyglideTests", dependencies: ["Skyglide"], path: "Tests"),
    ]
)
