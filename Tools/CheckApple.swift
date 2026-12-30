// Called inside Juicebox. Build in a fresh writable directory on the guest.
import Foundation

let files = FileManager.default
let source = URL(fileURLWithPath: files.currentDirectoryPath)
let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("three")
try files.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? files.removeItem(at: root.deletingLastPathComponent()) }
for item in ["Package.swift", "Sources", "Tests", "Examples"] {
    try files.copyItem(at: source.appendingPathComponent(item), to: root.appendingPathComponent(item))
}

// Linux SwiftPM can remove the root lock. Bazel retains a copy of it,
// separate from the Apple gallery's additional dependencies.
try files.copyItem(at: source.appendingPathComponent("Dependencies/Package.resolved"),
                   to: root.appendingPathComponent("Package.resolved"))

func run(_ args: [String], executable: String = "/usr/bin/xcrun") throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = args
    process.currentDirectoryURL = root
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        throw NSError(domain: "Three.AppleBuild", code: Int(process.terminationStatus),
                      userInfo: [NSLocalizedDescriptionKey: "Failed: \(executable) " + args.joined(separator: " ")])
    }
}

let lock = root.appendingPathComponent("Package.resolved")
let committed = try Data(contentsOf: lock)
try run(["swift", "build", "--build-tests", "--disable-automatic-resolution"])
if CommandLine.arguments.dropFirst().first == "--proof" {
    // Use the same isolated package and build products for swift test.
    // Only the captures directory is writable output in the checkout.
    let driver = source.appendingPathComponent(".ci/driver")
    let out = source.appendingPathComponent(".ci/captures")
    try files.copyItem(at: driver, to: root.appendingPathComponent("driver"))
    try run([out.path], executable: root.appendingPathComponent("driver/native_proof").path)
}
guard try Data(contentsOf: lock) == committed else {
    throw NSError(domain: "Mac SwiftPM changed Package.resolved", code: 1)
}
print("Mac SwiftPM used Package.resolved unchanged")
