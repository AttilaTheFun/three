// Reduce the compiler's symbol graphs to the surface available to clients
// importing Three and ThreeIsomer. No source paths or compiler IDs ship.
import Foundation

struct Graph: Decodable {
    struct Module: Decodable { let name: String }
    struct Symbol: Decodable {
        struct ID: Decodable { let precise: String }
        struct Kind: Decodable { let displayName: String }
        struct Comment: Decodable {
            struct Line: Decodable { let text: String }
            let lines: [Line]
        }
        struct Fragment: Decodable {
            let spelling: String
            let preciseIdentifier: String?
        }
        let identifier: ID
        let kind: Kind
        let pathComponents: [String]
        let declarationFragments: [Fragment]
        let docComment: Comment?

        func declaration(in module: String) -> Reference.Declaration {
            Reference.Declaration(
                name: pathComponents.suffix(from: pathComponents.count == 1 ? 0 : 1).joined(separator: "."),
                kind: kind.displayName,
                signature: declarationFragments.map(\.spelling).joined(),
                documentation: docComment?.lines.map(\.text).joined(separator: "\n"),
                module: module == "ThreeCore" ? "Three" : module)
        }
    }
    struct Relationship: Decodable { let source, target, kind: String }
    let module: Module
    let symbols: [Symbol]
    let relationships: [Relationship]
}

let arguments = CommandLine.arguments
let input = URL(fileURLWithPath: arguments[1])
let files = try FileManager.default.contentsOfDirectory(at: input, includingPropertiesForKeys: nil)
let graphs = try files.filter { $0.lastPathComponent.hasSuffix(".symbols.json") }.map {
    try JSONDecoder().decode(Graph.self, from: Data(contentsOf: $0))
}
var symbols: [String: Graph.Symbol] = [:]
var parents: [String: String] = [:]
var exported: [String: Graph.Symbol] = [:]
var members: [String: [Reference.Declaration]] = [:]
for graph in graphs {
    let module = graph.module.name
    for edge in graph.relationships where edge.kind == "inheritsFrom" {
        parents[edge.source] = edge.target
    }
    for symbol in graph.symbols where !symbol.identifier.precise.contains("::SYNTHESIZED::") {
        let name = symbol.pathComponents[0]
        if symbol.pathComponents.count > 1 {
            members[name, default: []].append(symbol.declaration(in: module))
        } else {
            symbols[symbol.identifier.precise] = symbol
            if module == "Three" { exported[name] = symbol }
        }
    }
}

let reference = exported.keys.sorted().map { name -> Reference in
    let item = exported[name]!
    // Follow e.g. Three.Scene to the original class in ThreeCore.
    let type = item.declarationFragments.compactMap { fragment in
        fragment.spelling == name ? fragment.preciseIdentifier.flatMap { symbols[$0] } : nil
    }.first ?? item
    let parent = parents[type.identifier.precise].flatMap { symbols[$0]?.pathComponents.first }
    let entries = (members[name] ?? []).sorted {
        ($0.kind, $0.name, $0.signature) < ($1.kind, $1.name, $1.signature)
    }
    return Reference(name: name, parent: parent, definition: type.declaration(in: "Three"), members: entries)
}
precondition(reference.contains { $0.name == "Scene" && $0.parent == "Object3D" })
precondition(reference.contains { $0.name == "RenderTarget" && $0.members.contains {
    $0.name == "init(frame:)" && $0.module == "ThreeIsomer"
} })
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try encoder.encode(reference).write(to: URL(fileURLWithPath: arguments[2]))
