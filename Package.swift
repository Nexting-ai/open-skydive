// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenSkydive",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "OpenSkydive", targets: ["OpenSkydive"]),
        .library(name: "AssistantCore", targets: ["AssistantCore"])
    ],
    targets: [
        .target(name: "AssistantCore"),
        .executableTarget(name: "OpenSkydive", dependencies: ["AssistantCore"]),
        .testTarget(name: "AssistantCoreTests", dependencies: ["AssistantCore"])
    ]
)
