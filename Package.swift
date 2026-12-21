// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpelldownHelper",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SpelldownCore"),
        .executableTarget(name: "SpelldownHelper", dependencies: ["SpelldownCore"]),
        .testTarget(name: "SpelldownCoreTests", dependencies: ["SpelldownCore"]),
    ],
    swiftLanguageModes: [.v5]
)
