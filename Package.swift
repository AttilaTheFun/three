// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Three",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "Three", targets: ["Three"]),
        .library(name: "ThreeIsomer", targets: ["ThreeIsomer"]),
    ],
    targets: [
        .target(name: "ThreeCore"),
        .target(name: "Three", dependencies: ["ThreeCore"]),
        .target(name: "ThreeIsomer", dependencies: ["Three"]),
    ],
    swiftLanguageModes: [.v6]
)
