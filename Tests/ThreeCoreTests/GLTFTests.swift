import Foundation
import Testing
import ThreeCore

private func swatches() throws -> Data {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    return try Data(contentsOf: root.appendingPathComponent("Examples/Gallery/Sources/Gallery/Assets/Swatches.glb"))
}

/// Repackage the same embedded payload after editing its JSON only.
private func changing(_ edit: (inout [String: Any]) -> Void) throws -> Data {
    let data = try swatches()
    let length = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self))) }
    var document = try #require(JSONSerialization.jsonObject(with: data[20..<(20 + length)]) as? [String: Any])
    edit(&document)
    var json = try JSONSerialization.data(withJSONObject: document)
    while !json.count.isMultiple(of: 4) { json.append(0x20) }
    let bin = data[(20 + length)...]
    let words: [UInt32] = [0x46546c67, 2, UInt32(20 + json.count + bin.count), UInt32(json.count), 0x4e4f534a]
    return words.withUnsafeBytes { Data($0) } + json + bin
}

@Test @MainActor func embeddedGLB() async throws {
    let gltf = try await GLTFLoader().load(swatches())
    gltf.scene.updateMatrixWorld()
    let mesh = try #require(gltf.nodes[1].children.first as? Mesh)
    #expect(gltf.nodes[1].name == "Swatches")
    #expect(mesh.matrixWorld.w.z == -1)
    #expect(mesh.matrixWorld.x.x == 0.875)
    #expect(mesh.geometry.data.indices == [0, 1, 2, 1, 3, 2])
    #expect(mesh.geometry.data.position(at: 3) == [1, -1, 0])
    let map = try #require(mesh.material.map)
    #expect(map.width == 2 && map.height == 2)
    #expect(map.rgba == [255,0,0,255, 0,255,0,255, 0,0,255,255, 255,255,255,255])
    #expect(!map.flipY && map.colorSpace == .sRGB)
}

@Test @MainActor func glbMatrixAndReuse() async throws {
    let data = try changing {
        let matrix: [Float] = [-2,0,0,0, 0,1,0,0, 0,0,1,0, 1,2,3,1]
        $0["nodes"] = [["mesh": 0, "matrix": matrix], ["mesh": 0]] as [[String: Any]]
        $0["scenes"] = [["nodes": [0, 1]]]
    }
    let gltf = try await GLTFLoader().load(data)
    gltf.scene.updateMatrixWorld()
    let a = try #require(gltf.nodes[0].children.first as? Mesh)
    let b = try #require(gltf.nodes[1].children.first as? Mesh)
    #expect(a.matrixWorld.determinant3 == -2)
    #expect(a.matrixWorld.w.xyz == [1, 2, 3])
    #expect(a.geometry === b.geometry)
    #expect(a.material === b.material)
}

@Test @MainActor func glbErrors() async throws {
    let loader = GLTFLoader()
    let draco = try changing { $0["extensionsRequired"] = ["KHR_draco_mesh_compression"] }
    await #expect(throws: GLTFError.requiredExtension("KHR_draco_mesh_compression")) {
        try await loader.load(draco)
    }
    let cycle = try changing { $0["nodes"] = [["children": [1]], ["children": [0]]] }
    await #expect(throws: GLTFError.malformed("Cyclic or multiply parented node")) {
        try await loader.load(cycle)
    }
    let bounds = try changing { $0["bufferViews"] = [["buffer": 0, "byteOffset": Int.max, "byteLength": 100]] }
    await #expect(throws: GLTFError.self) { try await loader.load(bounds) }
    let truncated = try swatches().dropLast()
    await #expect(throws: GLTFError.self) { try await loader.load(truncated) }
    let job = Task { @MainActor in try await loader.load(swatches()) }
    job.cancel()
    await #expect(throws: CancellationError.self) { try await job.value }
}
