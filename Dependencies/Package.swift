// swift-tools-version: 6.2
import PackageDescription

// Swift dependencies that Bazel resolves when cross-compiling from Linux.
let package = Package(
    name: "ThreeDependencies",
    dependencies: [
        .package(url: "https://github.com/AttilaTheFun/isomer.git",
                 exact: "0.80.1"),
    ]
)
