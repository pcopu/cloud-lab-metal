// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CloudLabMetal",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "CloudLabMetal", targets: ["CloudLabMetal"]),
        .library(name: "CloudLabFlight", targets: ["CloudLabFlight"])
    ],
    targets: [
        .target(name: "CloudLabMetal", path: "metal/CloudLabMetal", resources: [.copy("Generated/Resources")]),
        .target(name: "CloudLabFlight", dependencies: ["CloudLabMetal"], path: "metal/Flight")
    ]
)
