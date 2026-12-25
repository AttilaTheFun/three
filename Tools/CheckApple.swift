// Called inside Juicebox. Build in a fresh writable directory on the guest.
import Foundation

let files = FileManager.default
let source = URL(fileURLWithPath: files.currentDirectoryPath)
let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("three")
try files.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? files.removeItem(at: root.deletingLastPathComponent()) }
for item in ["Package.swift", "Package.resolved", "Sources", "Tests", "Examples"] {
    try files.copyItem(at: source.appendingPathComponent(item), to: root.appendingPathComponent(item))
}

func run(_ args: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process.arguments = args
    process.currentDirectoryURL = root
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        throw NSError(domain: "Three.AppleBuild", code: Int(process.terminationStatus),
                      userInfo: [NSLocalizedDescriptionKey: "Failed: xcrun " + args.joined(separator: " ")])
    }
}

try run(["swift", "build", "--build-tests", "--disable-automatic-resolution"])
for destination in ["generic/platform=iOS Simulator", "platform=macOS"] {
    try run(["xcodebuild", "-project", "Examples/Gallery/Three.xcodeproj", "-scheme", "ThreeGallery",
             "-destination", destination, "-derivedDataPath", root.appendingPathComponent("Derived").path,
             "CODE_SIGNING_ALLOWED=NO", "build"])
}
