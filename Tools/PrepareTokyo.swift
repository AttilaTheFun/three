// Run from the repository root. Writes only in a temporary folder.
// Requires Node 22, npx and shasum. The app has no dependency on these tools.
import Foundation

struct Scene: Decodable {
    struct Asset: Decodable {
        let upstream, sha256, unpackedSHA256, preparedSHA256: String?
    }
    let upstreamCommit: String
    let assets: [Asset]
}

struct PreparationError: Error { let message: String }

func run(_ args: [String]) throws -> String {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    task.arguments = args
    let pipe = Pipe()
    task.standardOutput = pipe
    try task.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw PreparationError(message: args.joined(separator: " ")) }
    return String(decoding: data, as: UTF8.self)
}

func verify(_ file: URL, _ digest: String) throws {
    let actual = try run(["shasum", "-a", "256", file.path])
    guard actual.hasPrefix(digest + " ") else { throw PreparationError(message: "Unexpected digest " + actual) }
    print(actual, terminator: "")
}

let manifest = URL(fileURLWithPath: "Fixtures/Tokyo/scene.json")
let scene = try JSONDecoder().decode(Scene.self, from: Data(contentsOf: manifest))
guard let asset = scene.assets.first, let path = asset.upstream, let sourceHash = asset.sha256,
      let unpackedHash = asset.unpackedSHA256, let outputHash = asset.preparedSHA256,
      CommandLine.arguments.count <= 2 else {
    throw PreparationError(message: "Use swift Tools/PrepareTokyo.swift [path/to/LittlestTokyo.glb]")
}
let files = FileManager.default
let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try files.createDirectory(at: folder, withIntermediateDirectories: false)
let input = folder.appendingPathComponent("LittlestTokyo.glb")
let unpacked = folder.appendingPathComponent("Unpacked.glb")
let output = folder.appendingPathComponent("Tokyo.glb")
if CommandLine.arguments.count == 2 {
    try files.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[1]), to: input)
} else {
    let source = "https://raw.githubusercontent.com/mrdoob/three.js/\(scene.upstreamCommit)/\(path)"
    _ = try run(["curl", "-fsSL", source, "-o", input.path])
}
try verify(input, sourceHash)
let cli = ["npx", "--yes", "@gltf-transform/cli@4.5.1"]
_ = try run(cli + ["copy", input.path, unpacked.path])
try verify(unpacked, unpackedHash)
_ = try run(cli + ["prune", unpacked.path, output.path,
                   "--keep-leaves", "true", "--keep-indices", "true", "--keep-solid-textures", "true",
                   "--keep-attributes", "false", "--vertex-layout", "separate"])
print(try run(["node", "Tools/CheckTokyo.mjs", unpacked.path, output.path]), terminator: "")
try verify(output, outputHash)
try verify(URL(fileURLWithPath: "Examples/Gallery/Sources/Gallery/Assets/Tokyo.glb"), outputHash)
