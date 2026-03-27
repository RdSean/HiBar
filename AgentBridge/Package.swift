// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AgentBridge",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "AgentBridge", targets: ["AgentBridge"])
    ],
    targets: [
        .executableTarget(
            name: "AgentBridge"
        ),
        .testTarget(
            name: "AgentBridgeTests",
            dependencies: ["AgentBridge"]
        )
    ]
)
