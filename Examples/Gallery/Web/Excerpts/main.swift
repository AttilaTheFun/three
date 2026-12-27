// Build the examples into the Swift site so the prerenderer can highlight
// the same source the browser shows, without an asynchronous fetch.
import Foundation

let files = CommandLine.arguments.dropFirst(2).map { URL(fileURLWithPath: $0) }
let demos = Dictionary(uniqueKeysWithValues: files.map { ($0.deletingPathExtension().lastPathComponent, $0) })
var generated = "// Generated from Gallery demo sources.\nenum Excerpts {\n"
for (name, demo, start, end) in [
    ("cube", "CubeDemo", "import Three", "    ///"),
    ("scenes", "CubeDemo", "    let scene =", "    func update"),
    ("materials", "LightingDemo", "        let box =", "        func layer"),
    ("instancing", "InstancesDemo", "        let material =", "        var seed:"),
    ("models", "ModelDemo", "        let data = try await GalleryAssets.load", "        if tokyo {"),
    ("rendering", "CubeDemo", "    func draw", "    ///"),
] {
    guard let file = demos[demo] else { fatalError("Missing input \(demo).swift") }
    let source = try String(contentsOf: file, encoding: .utf8)
    guard let from = source.range(of: start),
          let to = source.range(of: end, range: from.upperBound..<source.endIndex) else {
        fatalError("Cannot extract \(name) from \(demo).swift between '\(start)' and '\(end)'")
    }
    let body = source[from.lowerBound..<to.lowerBound]
    let indent = start.prefix { $0 == " " }.count
    var text = body.split(separator: "\n", omittingEmptySubsequences: false)
        .map { String($0.dropFirst(indent)) }.joined(separator: "\n").trimmingCharacters(in: .newlines)
    if name == "cube" { text += "\n}" }
    generated += "    static let \(name) = \(String(reflecting: text))\n"
}
generated += "}\n"
try generated.write(toFile: CommandLine.arguments[1], atomically: false, encoding: .utf8)
