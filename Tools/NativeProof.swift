// Bazel builds this command and two driver-enabled Gallery bundles just for
// Juicebox. The unsigned downloads live separately in .ci/packages.
import CoreGraphics
import Foundation
import ImageIO
import IsomerHeadless
import Metal

@main
struct NativeProof {
    let files = FileManager.default
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let out: URL
    var driver: URL { root.appendingPathComponent("driver") }
    let bench = ProcessInfo.processInfo.environment["THREE_BENCHMARK"] == "1"

    struct Failure: Error { let message: String }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw Failure(message: "Expected captures directory") }
        let proof = NativeProof(out: URL(fileURLWithPath: CommandLine.arguments[1]))
        try proof.capture()
    }

    func capture() throws {
        try files.createDirectory(at: out, withIntermediateDirectories: true)
        try run(["xcodebuild", "-version"])
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure(message: "No MTLDevice") }
        print("Metal device", device.name)
        try packageTests()
        setenv("ISOMER_PROOF", root.path, 1)
        try captureMac()
        try capturePhone()
        print("Apple proof ready")
    }

    @discardableResult
    func run(_ args: [String], capture: Bool = false, environment: [String: String] = [:]) throws -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        task.arguments = args
        task.environment = ProcessInfo.processInfo.environment.merging(environment) { _, v in v }
        let pipe = Pipe()
        if capture { task.standardOutput = pipe }
        if capture && args.first == "swift" { task.standardError = pipe }
        try task.run()
        let data = capture ? pipe.fileHandleForReading.readDataToEndOfFile() : Data()
        task.waitUntilExit()
        if task.terminationStatus != 0 {
            if capture { FileHandle.standardError.write(data) }
            throw Failure(message: "\(args) exited \(task.terminationStatus)")
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func packageTests() throws {
        let tests = try run(["swift", "test", "--skip-build", "--disable-automatic-resolution"], capture: true,
                            environment: ["THREE_CAPTURE": out.appendingPathComponent("offscreen.png").path])
        let results = tests.split(separator: "\n").filter { $0.contains("✔ Test ") }.joined(separator: "\n")
        guard results.contains("Test run with ") else { throw Failure(message: "Missing Apple test results") }
        print(results)
        try results.write(to: out.appendingPathComponent("tests.txt"), atomically: true, encoding: .utf8)
    }

    func fields(_ url: URL) throws -> [String: String] {
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        guard let dictionary = info as? [String: Any],
              let version = dictionary["CFBundleShortVersionString"] as? String, !version.isEmpty,
              let build = dictionary["CFBundleVersion"] as? String, !build.isEmpty else {
            throw Failure(message: "Missing version at " + url.path)
        }
        return ["version": version, "build": build]
    }

    func unpack(_ archive: String, mac: Bool) throws -> URL {
        let folder = root.appendingPathComponent(mac ? "desktop" : "simulator")
        try run(["ditto", "-x", "-k", driver.appendingPathComponent(archive).path, folder.path])
        let app = folder.appendingPathComponent(mac ? "Three.app" : "Payload/Three.app")
        let plist = app.appendingPathComponent(mac ? "Contents/Info.plist" : "Info.plist")
        let stamped = try fields(root.appendingPathComponent("Examples/Gallery/Info.plist"))
        guard try fields(plist) == stamped else { throw Failure(message: "Wrong app version in " + archive) }
        return app
    }

    func launch(_ platform: String, capture: String) throws -> HeadlessApp {
        try HeadlessApp(launcher: driver.appendingPathComponent(platform + "_launcher.sh").path,
                        environment: ["ISO_THREE_CAPTURE": capture, "ISO_THREE_PROOF": "1",
                                      "ISO_THREE_BENCHMARK": bench ? "1" : "0",
                                      "ISO_THREE_LAUNCH": String(Date().timeIntervalSince1970)],
                        fresh: false, timeout: 360)
    }

    func verifyFiles(_ folder: URL, copyTo destination: URL? = nil) throws {
        if let destination { try files.createDirectory(at: destination, withIntermediateDirectories: true) }
        let names = ["launch.txt", "tokyo-0.png", "tokyo-1.png", "cube-0.png", "cube-1.png"]
        let deadline = Date().addingTimeInterval(180)
        for name in names + (bench ? ["benchmark.txt"] : []) {
            let source = folder.appendingPathComponent(name)
            while !files.isReadableFile(atPath: source.path) {
                guard Date() < deadline else { throw Failure(message: "Timed out waiting for " + source.path) }
                Thread.sleep(forTimeInterval: 0.5)
            }
            if name.hasSuffix(".txt") { print(try String(contentsOf: source, encoding: .utf8)) }
            if let destination { try files.copyItem(at: source, to: destination.appendingPathComponent(name)) }
        }
    }

    // WindowServer can list the first window before it can capture it. Compare
    // decoded pixels so PNG metadata cannot prevent a pair from settling.
    func stablePicture(_ app: HeadlessApp, name: String) throws {
        var previous: Data?
        let deadline = Date().addingTimeInterval(90)
        repeat {
            if let id = try app.picture("gallery") {
                let png = root.appendingPathComponent("screens/\(id).png")
                if let source = CGImageSourceCreateWithURL(png as CFURL, nil),
                   let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                   let bytes = image.dataProvider?.data {
                    let pixels = bytes as Data
                    if pixels == previous {
                        try files.copyItem(at: png, to: out.appendingPathComponent(name + ".png"))
                        print("Two consecutive \(name) screenshots matched")
                        return
                    }
                    previous = pixels
                } else {
                    previous = nil
                }
            } else {
                previous = nil
            }
            Thread.sleep(forTimeInterval: 1)
        } while Date() < deadline
        throw Failure(message: "No two matching \(name) screenshots")
    }

    func captureMac() throws {
        let bundle = try unpack("Three.zip", mac: true)
        setenv("ISOMER_MAC_APP", bundle.path, 1)
        let folder = out.appendingPathComponent("Mac")
        let app = try launch("macos", capture: folder.path)
        defer { app.quit() }
        try verifyFiles(folder)
        try stablePicture(app, name: "macOS")
    }

    func capturePhone() throws {
        let sim = ["xcrun", "simctl"]
        let bundle = try unpack("Simulator.ipa", mac: false)
        let ident = try run(["plutil", "-extract", "CFBundleIdentifier", "raw",
                             bundle.appendingPathComponent("Info.plist").path], capture: true)
        // A fresh simulator avoids residue, including stale in-app captures.
        let id = try run(sim + ["create", "Three Proof", "iPhone 17"], capture: true)
        guard UUID(uuidString: id) != nil else { throw Failure(message: "Invalid simulator id " + id) }
        defer {
            _ = try? run(sim + ["shutdown", id])
            _ = try? run(sim + ["delete", id])
        }
        try run(sim + ["boot", id])
        try run(sim + ["bootstatus", id, "-b"])
        try run(sim + ["status_bar", id, "override", "--time", "9:41", "--dataNetwork", "wifi",
                       "--wifiMode", "active", "--wifiBars", "3", "--cellularMode", "active",
                       "--cellularBars", "4", "--operatorName", "", "--batteryState", "charged", "--batteryLevel", "100"])
        try run(sim + ["install", id, bundle.path])
        setenv("ISOMER_SIMULATOR", id, 1)
        setenv("ISOMER_BUNDLE_ID", ident, 1)
        let app = try launch("ios", capture: "Documents")
        defer { app.quit() }
        let location = try run(sim + ["get_app_container", id, ident, "data"], capture: true)
        let folder = URL(fileURLWithPath: location).appendingPathComponent("Documents")
        try verifyFiles(folder, copyTo: out.appendingPathComponent("iPhone"))
        try stablePicture(app, name: "iOS")
    }
}
