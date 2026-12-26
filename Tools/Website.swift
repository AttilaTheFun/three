// Assemble a static Pages tree with links to this release's binaries.
import Foundation

guard CommandLine.arguments.count == 5 else {
    print("Usage: swift Tools/Website.swift <version> <web_site> <capture.png> <output root>")
    exit(2)
}
let version = CommandLine.arguments[1]
let parts = version.split(separator: ".", omittingEmptySubsequences: false)
guard parts.count == 3, parts.allSatisfy({ UInt($0).map(String.init) == String($0) }) else {
    print("Invalid version")
    exit(2)
}
let app = URL(fileURLWithPath: CommandLine.arguments[2])
let poster = URL(fileURLWithPath: CommandLine.arguments[3])
let site = URL(fileURLWithPath: CommandLine.arguments[4])
let files = FileManager.default
try files.createDirectory(at: site, withIntermediateDirectories: true)
let page = try String(contentsOfFile: "Site/index.html", encoding: .utf8)
try page.replacingOccurrences(of: "VERSION", with: version)
    .write(to: site.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
try files.copyItem(at: URL(fileURLWithPath: ".github/icon.png"), to: site.appendingPathComponent("icon.png"))
try files.copyItem(at: poster, to: site.appendingPathComponent("tokyo.png"))
try files.copyItem(at: app.resolvingSymlinksInPath(), to: site.appendingPathComponent("app"))
for name in ["app/index.html", "app/app.wasm", "app/assets/Tokyo.glb", "app/assets/Daylight.png",
             "app/assets/Sky.png", "app/assets/Credits.md", "app/runtime/boot.js"] {
    guard files.isReadableFile(atPath: site.appendingPathComponent(name).path) else {
        print("Missing site file " + name)
        exit(1)
    }
}
