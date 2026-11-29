// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SimWall",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "SimWall",
            path: "Sources/SimWall",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SimWallTests",
            dependencies: ["SimWall"],
            path: "Tests/SimWallTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
