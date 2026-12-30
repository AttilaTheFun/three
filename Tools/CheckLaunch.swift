// Run in a fresh Juicebox desktop after signing credentials have been removed.
// Launch the unmodified download without a driver or capture flags.
import AppKit
import CoreGraphics
import Foundation

struct LaunchFailure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

func visibleWindow(pid: pid_t) -> Bool {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                             kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains { window in
        guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
              window[kCGWindowLayer as String] as? Int == 0,
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double
        else { return false }
        return width >= 160 && height >= 120 && (window[kCGWindowAlpha as String] as? Double ?? 1) > 0
    }
}

@MainActor
func check(archive: String, version: String) async throws {
    let files = FileManager.default
    let work = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: work) }
    let unpack = Process()
    unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    unpack.arguments = ["-x", "-k", archive, work.path]
    try unpack.run()
    unpack.waitUntilExit()
    guard unpack.terminationStatus == 0 else { throw LaunchFailure("Could not unpack signed ZIP") }

    let url = work.appendingPathComponent("Three.app")
    guard let bundle = Bundle(url: url), bundle.bundleIdentifier == "com.LoganShire.Three",
          bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version
    else { throw LaunchFailure("Unexpected app or version in signed ZIP") }
    let verify = Process()
    verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    verify.arguments = ["--verify", "--deep", "--strict", url.path]
    try verify.run()
    verify.waitUntilExit()
    guard verify.terminationStatus == 0 else { throw LaunchFailure("Mac app signature verification failed") }
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    defer { if !app.isTerminated { app.terminate() } }
    guard app.bundleURL?.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path else {
        throw LaunchFailure("Launch Services opened a different copy of Three")
    }
    let deadline = Date().addingTimeInterval(180)
    var appeared: Date?
    while Date() < deadline {
        guard !app.isTerminated else { throw LaunchFailure("Three quit during startup") }
        if visibleWindow(pid: app.processIdentifier) {
            let since = appeared ?? Date()
            appeared = since
            if Date().timeIntervalSince(since) >= 10 {
                print("Signed Three \(version) kept its window visible for 10 seconds")
                return
            }
        } else {
            appeared = nil
        }
        try await Task.sleep(nanoseconds: 500_000_000)
    }
    throw LaunchFailure("No sustained window for signed Three \(version)")
}

do {
    guard CommandLine.arguments.count == 3 else { throw LaunchFailure("Expected signed ZIP and version") }
    try await check(archive: CommandLine.arguments[1], version: CommandLine.arguments[2])
} catch {
    print("Launch check failed", error)
    exit(1)
}
