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
var pages = [("", "3D graphics for Swift"), ("quick-start", "Quick Start"),
             ("documentation", "Documentation"), ("examples", "Examples")]
// Use the same catalog the Swift views use. Every guide and example
// needs a real destination even before the browser has loaded Wasm.
for (section, file, kind) in [
    ("documentation", "Web/Browser.swift", "Guide"),
    ("examples", "Sources/Gallery/ExampleCatalog.swift", "Example"),
] {
    let source = try String(contentsOfFile: "Examples/Gallery/" + file, encoding: .utf8)
    let entries = source.matches(of: #/\b(Guide|Example)\(id: "([a-z0-9-]+)", title: "([^"]+)"/#)
        .filter { $0.1 == kind }
    guard !entries.isEmpty else { fatalError("Empty catalog in " + file) }
    pages.append((section + "/browse", "Browse " + section))
    for entry in entries { pages.append((section + "/" + entry.2, String(entry.3))) }
}
func basePath(_ path: String) -> String {
    path.isEmpty ? "./" : String(repeating: "../", count: path.split(separator: "/").count)
}
for (path, title) in pages {
    let directory = path.isEmpty ? site : site.appendingPathComponent(path)
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let prefetch = path.isEmpty ? """
    <link rel="preload" as="fetch" href="app/assets/Tokyo.glb" crossorigin>
    <link rel="preload" as="fetch" href="app/assets/Daylight.png" crossorigin>
    """ : ""
    try page.replacingOccurrences(of: "VERSION", with: version)
        .replacingOccurrences(of: "ROOT", with: basePath(path))
        .replacingOccurrences(of: "TITLE", with: title)
        .replacingOccurrences(of: "PREFETCH", with: prefetch)
        .write(to: directory.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
}
try files.copyItem(at: URL(fileURLWithPath: ".github/icon.png"), to: site.appendingPathComponent("icon.png"))
// Keep the full PNG capture for proofing. Preserve the alpha channel so
// one still works over both page backgrounds. WebCapture checks both.
let picture = site.appendingPathComponent("tokyo.webp")
let encode = Process()
encode.executableURL = URL(fileURLWithPath: "/usr/bin/env")
encode.arguments = ["convert", poster.path, "-strip", "-quality", "85",
                    "-define", "webp:alpha-quality=100", "-define", "webp:method=6", picture.path]
try encode.run()
encode.waitUntilExit()
guard encode.terminationStatus == 0 else { exit(1) }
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

// The split is stamped after prerendering. A different address on any
// entry page makes Full screen download the runtime again.
func checkSharedRuntime(in site: URL, paths: [String]) throws {
    let app = site.appendingPathComponent("app")
    let gallery = try String(contentsOf: app.appendingPathComponent("index.html"), encoding: .utf8)
    guard let stamp = gallery.firstMatch(of: #/app\.wasm(\?v=[0-9]+)"/#)?.1,
          FileManager.default.isReadableFile(atPath: app.appendingPathComponent("app.1.wasm").path)
    else { fatalError("Missing versioned Gallery runtime or its first part") }
    for path in paths + ["app"] {
        let file = site.appendingPathComponent(path).appendingPathComponent("index.html")
        let html = try String(contentsOf: file, encoding: .utf8)
        // WebKit resolves an inline dynamic import against the page URL
        // instead of <base>. A preload alone can hide the resulting 404.
        if path != "app" && !html.contains("import { boot } from \"./app/runtime/boot.js\(stamp)\"") {
            fatalError("Expected a static boot import in \(file.path)")
        }
        let base = basePath(path)
        let prefix = path == "app" ? "./" : "./app/"
        let wasm = prefix + "app.wasm" + stamp
        guard path == "app" || html.contains("<base href=\"\(base)\">"),
              html.contains("href=\"\(wasm)\""), html.contains("wasmURL: \"\(wasm)\""),
              html.contains("\"\(prefix)runtime/boot.js\(stamp)\"")
        else { fatalError("Mismatched runtime URL in \(file.path)") }
    }
}
try checkSharedRuntime(in: site, paths: pages.map { $0.0 })

// Highlighting can split a phrase across spans. Check the visible source
// text in the generated pages before any browser fetch can fill it in.
for (path, title) in pages {
    let file = site.appendingPathComponent(path).appendingPathComponent("index.html")
    let html = try String(contentsOf: file, encoding: .utf8)
    let text = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    guard !text.contains("Loading Swift") else { fatalError("Unresolved Swift excerpt on \(title)") }
    if path == "quick-start" || path == "documentation" {
        guard text.contains("let scene = Scene()"), text.contains("scene.add(cube)") else {
            fatalError("Missing prerendered Swift on \(title)")
        }
    }
}

let home = try String(contentsOf: site.appendingPathComponent("index.html"), encoding: .utf8)
for platform in ["ios.ipa", "macos.dmg"] {
    let name = "Three-\(version)-\(platform)"
    let link = "https://github.com/AttilaTheFun/three/releases/download/v\(version)/\(name)"
    guard home.contains("href=\"\(link)\"") else {
        fatalError("Missing download link for \(name)")
    }
}
