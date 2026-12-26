// Runs only in a disposable macOS desktop VM. Build unsigned packages
// once and take proof from the Release build and its simulator equivalent.
import Foundation
import Metal
import CoreGraphics

let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath)
let out = root.appendingPathComponent(".ci/captures")
let build = root.appendingPathComponent(".ci/Derived")
try fm.createDirectory(at: out, withIntermediateDirectories: true)

@discardableResult
func run(_ args: [String], capture: Bool = false, environment: [String:String] = [:]) throws -> String {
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
        throw NSError(domain: args[0], code: Int(task.terminationStatus))
    }
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

let packages = root.appendingPathComponent(".ci/packages")
let proof = ProcessInfo.processInfo.environment["THREE_BUILD_ONLY"] != "1"
let bench = ProcessInfo.processInfo.environment["THREE_BENCHMARK"] == "1"
try fm.createDirectory(at: packages, withIntermediateDirectories: true)
try run(["xcodebuild", "-version"])
if proof {
    guard let device = MTLCreateSystemDefaultDevice() else { fatalError("No MTLDevice") }
    print("Metal device", device.name)
    let tests = try run(["swift", "test", "--disable-automatic-resolution"], capture: true,
                        environment: ["THREE_CAPTURE": out.appendingPathComponent("offscreen.png").path])
    let results = tests.split(separator: "\n").filter { $0.contains("✔ Test ") }.joined(separator: "\n")
    guard results.contains("Test run with ") else { throw NSError(domain: "Missing Apple test results", code: 1) }
    print(results)
    try results.write(to: out.appendingPathComponent("tests.txt"), atomically: true, encoding: .utf8)
}

// Generated Info.plists take version fields from Xcode build settings.
func fields(_ url: URL) throws -> [String:String] {
    let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
    guard let dictionary = info as? [String:Any],
          let version = dictionary["CFBundleShortVersionString"] as? String, !version.isEmpty,
          let build = dictionary["CFBundleVersion"] as? String, !build.isEmpty else {
        throw NSError(domain: "Missing version at " + url.path, code: 1)
    }
    return ["MARKETING_VERSION": version, "CURRENT_PROJECT_VERSION": build]
}
let stamped = try fields(root.appendingPathComponent("Examples/Gallery/Info.plist"))

func buildApp(_ destination: String, suffix: String = "") throws -> URL {
    try run(["xcodebuild", "-quiet", "-project", "Examples/Gallery/Three.xcodeproj",
             "-scheme", "ThreeGallery", "-derivedDataPath", build.path, "-configuration", "Release",
             "-destination", destination, "CODE_SIGNING_ALLOWED=NO"] +
            stamped.map { $0.key + "=" + $0.value } + ["build"])
    let app = build.appendingPathComponent("Build/Products/Release" + suffix + "/Three.app")
    let plist = app.appendingPathComponent(suffix.isEmpty ? "Contents/Info.plist" : "Info.plist")
    guard try fields(plist) == stamped else { throw NSError(domain: "Wrong app version", code: 1) }
    return app
}

func waitFor(_ file: URL) throws {
    for _ in 0..<180 {
        if fm.fileExists(atPath: file.path) { return }
        Thread.sleep(forTimeInterval: 0.5)
    }
    throw NSError(domain: "Timed out waiting for " + file.lastPathComponent, code: 1)
}

func environment(_ folder: String, prefix: String = "") -> [String:String] {
    [prefix + "ISO_THREE_CAPTURE": folder,
     prefix + "ISO_THREE_PROOF": "1",
     prefix + "ISO_THREE_BENCHMARK": bench ? "1" : "0",
     prefix + "ISO_THREE_LAUNCH": String(Date().timeIntervalSince1970)]
}

func verifyFiles(_ folder: URL, copyTo destination: URL? = nil) throws {
    if let destination { try fm.createDirectory(at: destination, withIntermediateDirectories: true) }
    let files = ["launch.txt", "tokyo-0.png", "tokyo-1.png", "cube-0.png", "cube-1.png"]
    for name in files + (bench ? ["benchmark.txt"] : []) {
        let source = folder.appendingPathComponent(name)
        try waitFor(source)
        if name.hasSuffix(".txt") { print(try String(contentsOf: source, encoding: .utf8)) }
        if let destination { try fm.copyItem(at: source, to: destination.appendingPathComponent(name)) }
    }
}

func captureMac(_ mac: URL) throws {
    let folder = out.appendingPathComponent("Mac")
    let args = environment(folder.path).flatMap { ["--env", $0.key + "=" + $0.value] }
    try run(["open", "-n"] + args + [mac.path])
    try verifyFiles(folder)
    Thread.sleep(forTimeInterval: 1)
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String:Any]]
    guard let window = windows?.first(where: {
        $0["kCGWindowOwnerName"] as? String == "Three" && $0["kCGWindowLayer"] as? Int == 0
    }), let number = window["kCGWindowNumber"] as? Int, let pid = window["kCGWindowOwnerPID"] as? Int else {
        throw NSError(domain: "No Three window", code: 1)
    }
    try run(["screencapture", "-x", "-o", "-l", String(number), out.appendingPathComponent("macOS.png").path])
    try run(["kill", String(pid)])
}

struct Devices: Decodable {
    struct Device: Decodable { let name, udid, state: String }
    let devices: [String:[Device]]
}

func capturePhone() throws {
    let sim = ["xcrun", "simctl"]
    let json = try run(sim + ["list", "devices", "available", "-j"], capture: true)
    let devices = try JSONDecoder().decode(Devices.self, from: Data(json.utf8)).devices
    let phones = devices.keys.sorted().reversed().flatMap { devices[$0] ?? [] }.filter { $0.name.hasPrefix("iPhone") }
    guard let phone = phones.first(where: { $0.state == "Booted" }) ?? phones.first else { fatalError("No iPhone simulator") }
    print("Simulator", phone.name)
    let id = phone.udid
    if phone.state != "Booted" { try run(sim + ["boot", id]) }
    let app = try buildApp("id=" + id, suffix: "-iphonesimulator")
    try run(sim + ["bootstatus", id, "-b"])
    try run(sim + ["status_bar", id, "override", "--time", "9:41", "--dataNetwork", "wifi", "--wifiMode", "active",
                   "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4", "--operatorName", "",
                   "--batteryState", "charged", "--batteryLevel", "100"])
    let bundle = try run(["plutil", "-extract", "CFBundleIdentifier", "raw",
                          app.appendingPathComponent("Info.plist").path], capture: true)
    try run(sim + ["install", id, app.path])
    try run(sim + ["launch", id, bundle], environment: environment("Documents", prefix: "SIMCTL_CHILD_"))
    let location = try run(sim + ["get_app_container", id, bundle, "data"], capture: true)
    let folder = URL(fileURLWithPath: location).appendingPathComponent("Documents")
    try verifyFiles(folder, copyTo: out.appendingPathComponent("iPhone"))
    Thread.sleep(forTimeInterval: 1)
    let display = phone.name.contains("Duo") ? ["--display=1"] : []
    try run(sim + ["io", id, "screenshot"] + display + ["--mask=black", out.appendingPathComponent("iOS.png").path])
    try run(sim + ["terminate", id, bundle])
}

let mac = try buildApp("platform=macOS,arch=arm64")
if proof {
    try captureMac(mac)
    try capturePhone()
}
let phone = try buildApp("generic/platform=iOS", suffix: "-iphoneos")
let payload = build.appendingPathComponent("Payload")
try fm.createDirectory(at: payload, withIntermediateDirectories: true)
try fm.copyItem(at: phone, to: payload.appendingPathComponent("Three.app"))
// Verify each archive's bundle root on the Mac before copying it back to the signing job.
for (app, name, plist) in [(mac, "Three.zip", "Three.app/Contents/Info.plist"),
                           (payload, "Three.ipa", "Payload/Three.app/Info.plist")] {
    let archive = packages.appendingPathComponent(name)
    try run(["ditto", "-c", "-k", "--norsrc", "--keepParent", app.path, archive.path])
    try run(["unzip", "-tq", archive.path, plist])
}
print("Apple packages ready")
