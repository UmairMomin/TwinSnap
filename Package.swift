// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TwinSnap",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "TwinSnap"),
        .testTarget(name: "TwinSnapTests", dependencies: ["TwinSnap"]),
    ],
    swiftLanguageModes: [.v5]
)
