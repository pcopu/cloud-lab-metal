// swift-tools-version: 5.9
import PackageDescription

// The app is a consumer, never a dependency of the renderer or its verifier.
let package = Package(
    name: "CloudLabDemo",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "Engine", path: "../..")],
    targets: [
        .executableTarget(name: "CloudLabDemo", dependencies: [
            .product(name: "CloudLabMetal", package: "Engine"),
            .product(name: "CloudLabFlight", package: "Engine")
        ], path: "Sources")
    ]
)
