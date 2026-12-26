// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Gallery",
    platforms: [.macOS(.v14), .iOS(.v17)],
    dependencies: [
        .package(url: "https://github.com/AttilaTheFun/shireworks_kit.git", exact: "0.5.3"),
        .package(name: "Three", path: "../.."),
        .package(url: "https://github.com/AttilaTheFun/isomer.git",
                 exact: "0.81.1"),
    ],
    targets: [
        .executableTarget(name: "Gallery", dependencies: [
            .product(name: "ShireworksKit", package: "shireworks_kit",
                     condition: .when(platforms: [.iOS, .macOS])),
            .product(name: "Three", package: "Three"),
            .product(name: "ThreeIsomer", package: "Three"),
            .product(name: "Isomer", package: "isomer"),
        ], resources: [.copy("Assets"), .copy("IsomerThirdPartyNotices.txt")]),
        .testTarget(name: "GalleryTests", dependencies: [
            "Gallery",
            .product(name: "Three", package: "Three"),
        ]),
    ]
)
