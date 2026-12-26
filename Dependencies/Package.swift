// swift-tools-version: 6.2
import PackageDescription

// Swift dependencies that Bazel resolves when cross-compiling from Linux.
let package = Package(
    name: "ThreeDependencies",
    dependencies: [
        .package(url: "https://github.com/AttilaTheFun/isomer.git",
                 revision: "329a457775caab18d4538c878269f5ad91abd5d4"),
    ]
)
