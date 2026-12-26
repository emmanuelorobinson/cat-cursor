// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "cat-cursor",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CatKit", swiftSettings: [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))]),
        .executableTarget(name: "CatCursor", dependencies: ["CatKit"]),
        .testTarget(name: "CatKitTests", dependencies: ["CatKit"]),
    ]
)
