// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Narplayer",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Narplayer", targets: ["Narplayer"])
    ],
    targets: [
        .target(name: "NarplayerCore"),
        .executableTarget(name: "Narplayer", dependencies: ["NarplayerCore"]),
        .testTarget(name: "NarplayerCoreTests", dependencies: ["NarplayerCore"])
    ],
    swiftLanguageModes: [.v5]
)
