// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WakeBridge",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "WakeBridgeCore", targets: ["WakeBridgeCore"]),
        .executable(name: "WakeBridge", targets: ["WakeBridge"])
    ],
    targets: [
        .target(name: "WakeBridgeCore"),
        .executableTarget(
            name: "WakeBridge",
            dependencies: ["WakeBridgeCore"]
        ),
        .testTarget(
            name: "WakeBridgeCoreTests",
            dependencies: ["WakeBridgeCore"]
        )
    ]
)
