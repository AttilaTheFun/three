// Validate the Bazel archives on Linux before the release job receives credentials.
import Foundation

enum BundleError: Error {
    case invalid(String)
}

func read(_ archive: String, _ path: String) throws -> Data {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    process.arguments = ["-p", archive, path]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0, !data.isEmpty else { throw BundleError.invalid(path) }
    return data
}

guard CommandLine.arguments.count == 3 else { throw BundleError.invalid("expected package directory and version") }
let root = CommandLine.arguments[1]
let version = CommandLine.arguments[2]
let source = try Data(contentsOf: URL(fileURLWithPath: "Examples/Gallery/Info.plist"))
let stamp = try PropertyListSerialization.propertyList(from: source, format: nil) as? [String: Any]
guard let build = stamp?["CFBundleVersion"] as? String else { throw BundleError.invalid("build") }

for mac in [false, true] {
    let path = root + (mac ? "/Three.zip" : "/Three.ipa")
    let app = mac ? "Three.app/Contents/" : "Payload/Three.app/"
    let resources = app + (mac ? "Resources/" : "")
    let plist = try read(path, app + "Info.plist")
    guard let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
          info["CFBundleIdentifier"] as? String == "com.LoganShire.Three",
          info["CFBundleExecutable"] as? String == "Three",
          info["CFBundleName"] as? String == "Three",
          info["CFBundlePackageType"] as? String == "APPL",
          info["CFBundleShortVersionString"] as? String == version,
          info["CFBundleVersion"] as? String == build,
          info[mac ? "LSMinimumSystemVersion" : "MinimumOSVersion"] as? String == (mac ? "14.0" : "17.0"),
          let urls = info["CFBundleURLTypes"] as? [[String: Any]],
          urls.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains("three") == true })
    else { throw BundleError.invalid(path + " Info.plist") }

    _ = try read(path, app + (mac ? "MacOS/Three" : "Three"))
    _ = try read(path, resources + "Assets.car")
    if mac {
        guard info["CFBundleIconName"] as? String == "AppIcon",
              info["CFBundleIconFile"] as? String == "AppIcon" else { throw BundleError.invalid("Mac icon") }
        _ = try read(path, resources + "AppIcon.icns")
    } else {
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            guard let icons = info[key] as? [String: Any],
                  let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
                  primary["CFBundleIconName"] as? String == "AppIcon" else { throw BundleError.invalid(key) }
        }
    }
    _ = try read(path, resources + "IsomerThirdPartyNotices.txt")
    let assets = URL(fileURLWithPath: "Examples/Gallery/Sources/Gallery/Assets")
    for file in try FileManager.default.contentsOfDirectory(at: assets, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
        let member = resources + "Assets/" + file.lastPathComponent
        guard try read(path, member) == Data(contentsOf: file) else { throw BundleError.invalid(member) }
    }
    print("Verified", path, version, build)
}
