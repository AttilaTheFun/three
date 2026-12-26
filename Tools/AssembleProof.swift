// Add verified images to build_tools tests-proof's format 2 manifest.
// Usage: swift Tools/AssembleProof.swift <proof folder> <Apple captures> <web output prefix>
import Foundation

struct InvalidProof: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

func output(_ program: String, _ arguments: [String]) throws -> String {
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: program)
    task.arguments = arguments
    task.standardOutput = pipe
    try task.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw InvalidProof(program) }
    return String(decoding: data, as: UTF8.self)
}

guard CommandLine.arguments.count == 4 else { throw InvalidProof("Expected proof, captures and web prefix") }
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let apple = CommandLine.arguments[2], web = CommandLine.arguments[3]
let manifest = folder.appendingPathComponent("proof.json")
guard var proof = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String:Any],
      proof["format"] as? Int == 2, proof["app"] as? String == "Three",
      var items = proof["items"] as? [[String:Any]],
      items.compactMap({ $0["id"] as? String }).sorted() == ["tests/apple", "tests/linux"],
      items.allSatisfy({
          $0["kind"] as? String == "tests" && $0["result"] as? String == "passed"
              && ($0["tests"] as? Int ?? 0) > 0 && $0["failures"] as? Int == 0
      }) else {
    throw InvalidProof("Missing or failing test suite")
}

func screen(_ id: String, _ title: String, _ source: String, square: Bool = true) throws {
    let relative = "screens/\(id).png"
    let file = folder.appendingPathComponent(relative)
    let fm = FileManager.default
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.copyItem(at: URL(fileURLWithPath: source), to: file)
    let info = try output("/usr/bin/identify", ["-format", "%w %h %k", file.path])
    let values = info.split(separator: " ").compactMap { Int($0) }
    guard values.count == 3, values[0] > 0, values[1] > 0, values[2] > 1,
          !square || (values[0] == 512 && values[1] == 512) else {
        throw InvalidProof("Empty image or wrong dimensions: " + id)
    }
    guard let hash = try output("/usr/bin/sha256sum", [file.path]).split(separator: " ").first,
          hash.count == 64 else { throw InvalidProof("Missing hash: " + id) }
    items.append(["id": id, "kind": "screen", "title": title, "file": relative, "sha256": String(hash),
                  "width": values[0], "height": values[1]])
}

try screen("ios/gallery", "Littlest Tokyo on iPhone Simulator", apple + "/iOS.png", square: false)
try screen("macos/gallery", "Littlest Tokyo on Mac", apple + "/macOS.png", square: false)
try screen("web/gallery", "Littlest Tokyo in the browser · Wasm and WebGPU", web + ".gallery.png")
for (platform, label, prefix) in [("ios", "iPhone Simulator", apple + "/iPhone/"),
                                  ("macos", "macOS", apple + "/Mac/"),
                                  ("web", "WebGPU", web + ".")] {
    for (demo, name) in [("tokyo", "Littlest Tokyo"), ("cube", "Textured cube")] {
        for time in 0...1 {
            let frame = "\(demo)-\(time)"
            try screen(platform + "/" + frame, "\(name) · \(label) · \(time) s", prefix + frame + ".png")
        }
    }
}
for (demo, name) in [("instances", "10,000 instances"), ("glb", "Embedded GLB"), ("lighting", "Blending and lighting")] {
    try screen("web/" + demo, name + " · WebGPU", web + "." + demo + ".png")
}
try screen("macos/probe", "Metal offscreen readback", apple + "/offscreen.png")
try screen("web/probe", "WebGPU probe after offscreen readback", web)
for device in ["desktop", "phone"] {
    for scheme in ["light", "dark"] {
        let name = "site-" + device + "-" + scheme
        try screen("web/" + name, "Three website · \(device) · \(scheme)", web + "." + name + ".png", square: false)
    }
}
proof["items"] = items
try JSONSerialization.data(withJSONObject: proof, options: [.prettyPrinted, .sortedKeys])
    .write(to: manifest, options: .atomic)
print("Three proof contains \(items.count) items")
