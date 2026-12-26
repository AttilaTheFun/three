// swift-tools-version: 6.2
import PackageDescription

// Keep signing tools and their dependencies out of the library and the Wasm module.
let package = Package(
    name: "ThreeRelease",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/AttilaTheFun/build_tools.git", exact: "0.13.0")]
)
