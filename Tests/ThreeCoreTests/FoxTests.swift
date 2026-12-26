import Foundation
import Testing
import ThreeCore

@Test @MainActor func deformedTriangleNormals() async throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Examples/Gallery/Sources/Gallery/Assets/Fox.glb"))
    let source = try await GLTFLoader().load(data)
    #expect(source.animations.map(\.name) == ["Survey", "Walk", "Run"])
    for (index, model) in try [source, source.clone(), source.clone()].enumerated() {
        let mixer = AnimationMixer(model)
        try mixer.play(index)
        try mixer.setTime(0.42)
        let node = try #require(model.nodes.first { $0.name == "fox" })
        let mesh = try #require(node.children.first as? Mesh)
        let geometry = mesh.geometry.data
        #expect(geometry.vertexCount == 1728)
        for i in stride(from: 0, to: geometry.vertexCount, by: 3) {
            let a = geometry.position(at: i)
            let normal = normalized(cross(geometry.position(at: i+1) - a, geometry.position(at: i+2) - a))
            if normal == .zero { continue }
            for vertex in i...i+2 {
                let offset = 10 * vertex + 3
                let packed = geometry.packed
                let actual = Vector3(packed[offset], packed[offset+1], packed[offset+2])
                try #require(dot(normal, actual) > 0.9999)
            }
        }
    }
}
