// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpeningKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "OpeningKit", targets: ["OpeningKit"])],
    targets: [
        .target(name: "OpeningKit", resources: [.process("Resources")]),
        .testTarget(name: "OpeningKitTests", dependencies: ["OpeningKit"]),
    ]
)
