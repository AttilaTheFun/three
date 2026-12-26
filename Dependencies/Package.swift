// swift-tools-version: 6.2
import PackageDescription

// Gallery build dependencies. The library manifest stays independent of the app.
let package = Package(
    name: "ThreeDependencies",
    dependencies: [
        .package(url: "https://github.com/AttilaTheFun/shireworks_kit.git", exact: "0.5.3"),
        .package(url: "https://github.com/AttilaTheFun/isomer.git",
                 exact: "0.80.1"),
    ]
)
