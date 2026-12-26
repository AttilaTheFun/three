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
// The app and its enclosing pages must fetch the same build of the runtime.
let gallery = try String(contentsOf: app.appendingPathComponent("index.html"), encoding: .utf8)
let preloads = gallery.split(separator: "\n").filter {
    $0.contains("<link rel=\"preload\"") || $0.contains("<link rel=\"modulepreload\"")
}.joined(separator: "\n").replacingOccurrences(of: "href=\"./", with: "href=\"./app/")
guard let stamp = preloads.firstMatch(of: #/app\.wasm(\?v=[0-9]+)"/#)?.1,
      preloads.contains("runtime/boot.js\(stamp)\"") else {
    fatalError("Missing Isomer's versioned Wasm and runtime preload links")
}
let page = try String(contentsOfFile: "Site/index.html", encoding: .utf8)
    .replacingOccurrences(of: "STAMP", with: String(stamp))
    .replacingOccurrences(of: "PRELOADS", with: preloads)
let pages = [("", "3D graphics for Swift"), ("quick-start", "Quick Start"),
             ("documentation", "Documentation"), ("examples", "Examples")]
for (path, title) in pages {
    let directory = path.isEmpty ? site : site.appendingPathComponent(path)
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let prefetch = path.isEmpty ? """
    <link rel="preload" as="fetch" href="app/assets/Tokyo.glb" crossorigin>
    <link rel="preload" as="fetch" href="app/assets/Daylight.png" crossorigin>
    """ : ""
    try page.replacingOccurrences(of: "VERSION", with: version)
        .replacingOccurrences(of: "ROOT", with: path.isEmpty ? "./" : "../")
        .replacingOccurrences(of: "TITLE", with: title)
        .replacingOccurrences(of: "PREFETCH", with: prefetch)
        .write(to: directory.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
}
// Excerpts come from the same Swift files that were just compiled into the gallery.
let sources = URL(fileURLWithPath: "Examples/Gallery/Sources/Gallery")
for (name, demo, start, end) in [
    ("CubeDemo", "CubeDemo", "import Three", "    ///"),
    ("scenes", "CubeDemo", "    let scene =", "    func update"),
    ("materials", "LightingDemo", "        let box =", "        func layer"),
    ("instancing", "InstancesDemo", "        let material =", "        var seed:"),
    ("models", "ModelDemo", "        let data = try await GalleryAssets.load", "        if tokyo {"),
    ("rendering", "CubeDemo", "    func draw", "    ///"),
] {
    let source = try String(contentsOf: sources.appendingPathComponent(demo + ".swift"), encoding: .utf8)
    guard let from = source.range(of: start), let to = source.range(of: end, range: from.upperBound..<source.endIndex) else {
        fatalError("Missing website example in " + demo)
    }
    var example = String(source[from.lowerBound..<to.lowerBound])
    if name == "CubeDemo" {
        example = example.trimmingCharacters(in: .newlines) + "\n}"
    } else {
        let indent = start.prefix { $0 == " " }.count
        example = example.split(separator: "\n").map { String($0.dropFirst(indent)) }.joined(separator: "\n")
    }
    try example.write(to: site.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
}
try files.copyItem(at: URL(fileURLWithPath: ".github/icon.png"), to: site.appendingPathComponent("icon.png"))
try files.copyItem(at: poster, to: site.appendingPathComponent("tokyo.png"))
try files.copyItem(at: app.resolvingSymlinksInPath(), to: site.appendingPathComponent("app"))
for name in ["app/index.html", "app/app.wasm", "app/assets/Tokyo.glb", "app/assets/Daylight.png",
             "app/assets/reference.json", "app/assets/Sky.png", "app/assets/Credits.md", "app/runtime/boot.js"] {
    guard files.isReadableFile(atPath: site.appendingPathComponent(name).path) else {
        print("Missing site file " + name)
        exit(1)
    }
}

// Render the actual SwiftUI views at each address after its assets are in place.
let render = Process()
render.executableURL = URL(fileURLWithPath: "/usr/bin/env")
render.arguments = ["bazel", "run", "-c", "opt", "//Site:prerender", "--", site.path] +
    pages.map { $0.0.isEmpty ? "index.html" : $0.0 + "/index.html" }
try render.run()
render.waitUntilExit()
guard render.terminationStatus == 0 else { exit(1) }

let home = try String(contentsOf: site.appendingPathComponent("index.html"), encoding: .utf8)
for platform in ["ios.ipa", "macos.dmg"] {
    let name = "Three-\(version)-\(platform)"
    let link = "https://github.com/AttilaTheFun/three/releases/download/v\(version)/\(name)"
    guard home.contains("href=\"\(link)\"") else {
        fatalError("Missing download link for \(name)")
    }
}
