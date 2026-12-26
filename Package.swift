// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeepWarm",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "WarmCore"),
        .executableTarget(name: "KeepWarm", dependencies: ["WarmCore"]),
        .testTarget(name: "WarmCoreTests", dependencies: ["WarmCore"]),
    ]
)
