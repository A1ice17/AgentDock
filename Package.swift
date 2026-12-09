// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AgentDock",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AgentDock", path: "Sources/AgentDock")
    ]
)
