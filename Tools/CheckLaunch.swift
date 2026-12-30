// Run in a fresh Juicebox desktop after signing credentials have been removed.
// Launch the unmodified download without a driver or capture flags.
import AppKit
import CoreGraphics
import Foundation

struct LaunchFailure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

func visibleWindow(pid: pid_t) -> CGWindowID? {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                             kCGNullWindowID) as? [[String: Any]] ?? []
    for window in windows {
        guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
              window[kCGWindowLayer as String] as? Int == 0,
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double,
              width >= 160, height >= 120, (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              let id = window[kCGWindowNumber as String] as? CGWindowID else { continue }
        return id
    }
    return nil
}

// The normal download animates. Sample inside the window, away from its
// title and controls, without requiring two frames of the movie to match.
@MainActor
func hasContent(window: CGWindowID, work: URL) throws -> Bool {
    let png = work.appendingPathComponent(UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: png) }
    let shot = Process()
    shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    shot.arguments = ["-x", "-o", "-l", String(window), png.path]
    try shot.run()
    shot.waitUntilExit()
    guard shot.terminationStatus == 0, let data = try? Data(contentsOf: png),
          let bitmap = NSBitmapImageRep(data: data) else {
        print("Window \(window) has no readable capture yet (screencapture exit \(shot.terminationStatus))")
        return false
    }
    try data.write(to: work.appendingPathComponent("last.png"), options: .atomic)
    var colors = Set<Int>()
    for y in 8..<24 {
        for x in 8..<24 {
            guard let sample = bitmap.colorAt(x: bitmap.pixelsWide * x / 32, y: bitmap.pixelsHigh * y / 32),
                  let c = sample.usingColorSpace(.sRGB) else { continue }
            colors.insert(Int(c.redComponent * 15) * 256 + Int(c.greenComponent * 15) * 16 + Int(c.blueComponent * 15))
        }
    }
    print("Window \(window) has \(colors.count) sampled colors")
    return colors.count >= 8
}

@MainActor
func check(archive: String, version: String) async throws {
    let files = FileManager.default
    let work = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: work, withIntermediateDirectories: true)
    let last = work.appendingPathComponent("last.png")
    defer {
        // Keep a diagnostic on failure only, separate from the fixed-frame proof.
        if files.fileExists(atPath: last.path) {
            let diagnostic = files.temporaryDirectory.appendingPathComponent("Three-\(work.lastPathComponent).png")
            do {
                try files.moveItem(at: last, to: diagnostic)
                print("Last signed window capture at", diagnostic.path)
            } catch { print("Could not retain the last window capture", error) }
        }
        try? files.removeItem(at: work)
    }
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
    var visible: CGWindowID?
    var appeared = Date()
    var painted = false
    while Date() < deadline {
        guard !app.isTerminated else { throw LaunchFailure("Three quit during startup") }
        if let window = visibleWindow(pid: app.processIdentifier) {
            if visible != window {
                visible = window
                appeared = Date()
                painted = false
            }
            if Date().timeIntervalSince(appeared) >= 10 {
                if try hasContent(window: window, work: work) {
                    if painted && !app.isTerminated {
                        try files.removeItem(at: last)
                        print("Three \(version) signature valid, window drawn in Juicebox")
                        return
                    }
                    painted = true
                } else {
                    painted = false
                }
            }
        } else {
            visible = nil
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
