// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Three",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "CThreeImages"),
        .target(name: "ThreeCore", dependencies: ["CThreeImages"]),
        .testTarget(name: "ThreeCoreTests", dependencies: ["ThreeCore"]),
    ],
    swiftLanguageModes: [.v6]
)

// Off Apple, Bazel supplies Metal and the platform host. Keep portable tests
// independent of application toolchains and SwiftUI on Linux.
#if os(macOS)
package.dependencies = [
    .package(url: "https://github.com/AttilaTheFun/isomer.git",
             exact: "0.80.1"),
]
package.products = [
    .library(name: "Three", targets: ["Three"]),
    .library(name: "ThreeIsomer", targets: ["ThreeIsomer"]),
]
package.targets += [
    .testTarget(name: "ThreeTests", dependencies: [
        "Three", "ThreeIsomer", .product(name: "Isomer", package: "isomer"),
    ]),
    .target(name: "Three", dependencies: ["ThreeCore"]),
    .target(name: "ThreeIsomer", dependencies: [
        "Three", .product(name: "Isomer", package: "isomer"),
    ]),
]
#endif
