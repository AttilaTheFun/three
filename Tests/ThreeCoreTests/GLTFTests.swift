import Foundation
import Testing
import ThreeCore

private func swatches() throws -> Data {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    return try Data(contentsOf: root.appendingPathComponent("Examples/Gallery/Sources/Gallery/Assets/Swatches.glb"))
}

/// Repackage the fixture after editing its JSON and optionally replacing
/// the first few floats in the vertex buffer.
private func changing(vertices: [Float] = [], _ edit: (inout [String: Any]) -> Void) throws -> Data {
    let data = try swatches()
    let length = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self))) }
    var document = try #require(JSONSerialization.jsonObject(with: data[20..<(20 + length)]) as? [String: Any])
    edit(&document)
    var json = try JSONSerialization.data(withJSONObject: document)
    while !json.count.isMultiple(of: 4) { json.append(0x20) }
    var bin = Data(data[(20 + length)...])
    if !vertices.isEmpty {
        // Skip the BIN chunk header. The embedded image follows the geometry.
        vertices.withUnsafeBytes { bin.replaceSubrange(8..<(8 + $0.count), with: $0) }
    }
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
    let gltf = try await GLTFLoader(shading: .metallicRoughness).load(data)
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

@Test @MainActor func tokyoKeyframes() async throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Examples/Gallery/Sources/Gallery/Assets/Tokyo.glb"))
    let gltf = try await GLTFLoader(shading: .metallicRoughness).load(data)
    #expect(gltf.nodes.count == 214)
    #expect(gltf.animations.first?.duration == 10)
    #expect(gltf.animations.first?.name == "Take 001")
    let mixer = AnimationMixer(gltf)
    try mixer.play()
    let first = gltf.nodes.map(\.matrixWorld)
    let mesh = try #require(gltf.nodes[8].children.first as? Mesh)
    let start = mesh.geometry.data.packed
    try mixer.update(1)
    #expect(gltf.nodes.map(\.matrixWorld) != first)
    #expect(mesh.geometry.data.packed != start)
    try mixer.setTime(10)
    #expect(gltf.nodes.map(\.matrixWorld) == first)
    #expect(mesh.geometry.data.packed == start)
}

@Test @MainActor func materialSampling() async throws {
    let bytes = try changing {
        $0["samplers"] = [["wrapT": 33648, "magFilter": 9728, "minFilter": 9986]]
        let pbr: [String: Any] = ["metallicFactor": 0.25, "roughnessFactor": 0.5, "baseColorTexture": ["index": 0]]
        $0["materials"] = [["pbrMetallicRoughness": pbr, "occlusionTexture": ["index": 0],
                            "emissiveTexture": ["index": 0]]]
    }
    let gltf = try await GLTFLoader(shading: .metallicRoughness).load(bytes)
    let mesh = try #require(gltf.nodes[1].children.first as? Mesh)
    let material = try #require(mesh.material as? MeshStandardMaterial)
    let color = try #require(material.map)
    #expect(color.sampling == TextureSampling(wrapS: .repeatUV, wrapT: .mirroredRepeat,
                                              min: .nearest, mag: .nearest, mip: .linear))
    #expect(color === material.emissiveMap)
    #expect(material.aoMap?.colorSpace == .linear)
    #expect(color.colorSpace == .sRGB)
    let clone = try #require(material.clone() as? MeshStandardMaterial)
    #expect(clone.metalness == 0.25 && clone.roughness == 0.5)
    #expect(clone.aoMap === material.aoMap)
    let texture = color.clone()
    #expect(texture.sampling == color.sampling)
    texture.sampling.wrapS = .clampToEdge
    #expect(color.sampling.wrapS == .repeatUV)
    let invalid = try changing { $0["samplers"] = [["minFilter": 9999]] }
    await #expect(throws: GLTFError.malformed("Texture filter")) { try await GLTFLoader().load(invalid) }
}


/// Two triangle faces with disjoint corners and opposite winding.
@Test @MainActor func nonIndexedTriangles() async throws {
    let positions: [Float] = [0,0,0, 0,1,0, 0,0,1, 0,0,0, 0,0,1, 0,1,0]
    func triangles(_ values: [Float], normals: Bool = false) throws -> Data {
        try changing(vertices: values) {
            var attributes = ["POSITION": 0]
            if normals { attributes["NORMAL"] = 1 }
            $0["meshes"] = [["primitives": [["attributes": attributes]]]]
            $0["bufferViews"] = [["buffer": 0, "byteLength": values.count * 4]]
            $0["images"] = []
            $0["textures"] = []
            $0["materials"] = []
            var stream: [String: Any] = ["bufferView": 0, "count": values.count / (normals ? 6 : 3),
                                         "type": "VEC3", "componentType": 5126]
            var streams = [stream]
            if normals {
                stream["byteOffset"] = values.count * 2
                streams.append(stream)
            }
            $0["accessors"] = streams
        }
    }
    let loader = GLTFLoader()
    func geometry(_ data: Data) async throws -> GeometryData {
        let model = try await loader.load(data)
        let mesh = try #require(model.nodes[1].children.first as? Mesh)
        return mesh.geometry.data
    }
    let faces = try await geometry(triangles(positions))
    #expect(faces.indices == [0, 1, 2, 3, 4, 5])
    for i in 0..<6 {
        let normal = Array(faces.packed[(10 * i + 3)...(10 * i + 5)])
        #expect(normal == [i < 3 ? 1 : -1, 0, 0])
    }
    let supplied = try await geometry(triangles(Array(positions.prefix(9)) + [0,1,0, 0,0,1, 1,0,0], normals: true))
    #expect(Array(supplied.packed[3...5]) == [0, 1, 0])
    let degenerate = try await geometry(triangles(Array(repeating: 0, count: 9)))
    #expect(degenerate.packed.allSatisfy { $0.isFinite })
    await #expect(throws: GLTFError.self) { try await loader.load(triangles(Array(positions.prefix(12)))) }
}

@Test @MainActor func independentAnimationClones() async throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Examples/Gallery/Sources/Gallery/Assets/Tokyo.glb"))
    let source = try await GLTFLoader().load(data)
    let owner = Group()
    owner.add(source.scene)
    let mixer = AnimationMixer(source)
    try mixer.play()
    try mixer.setTime(1)
    let original = try #require(source.nodes[8].children.first as? Mesh)
    let pose = original.geometry.data.packed
    let before = source.nodes.map(\.matrixWorld)
    original.layers.enable(8)
    let a = try source.clone(), b = try source.clone()
    #expect(a.scene.parent == nil && source.scene.parent === owner)
    #expect(a.nodes.map(\.name) == source.nodes.map(\.name))
    #expect(zip(source.nodes, a.nodes).allSatisfy { $0 !== $1 })
    let first = try #require(a.nodes[8].children.first as? Mesh)
    let second = try #require(b.nodes[8].children.first as? Mesh)
    #expect(first.layers == original.layers)
    first.layers.disable(8)
    #expect(second.layers.isEnabled(8) && original.layers.isEnabled(8))
    #expect(first.geometry !== original.geometry && first.geometry !== second.geometry)
    #expect(first.material === original.material && first.material === second.material)
    #expect(first.geometry.data.packed == pose && second.geometry.data.packed == pose)
    let aMixer = AnimationMixer(a), bMixer = AnimationMixer(b)
    try aMixer.play()
    let sample = first.geometry.data.packed
    #expect(sample != pose && second.geometry.data.packed == pose)
    try bMixer.play()
    try bMixer.setTime(2)
    #expect(second.geometry.data.packed != sample)
    #expect(first.geometry.data.packed == sample)
    #expect(original.geometry.data.packed == pose)
    #expect(source.nodes.map(\.matrixWorld) == before)

    // A skeleton can live outside the selected scene. Its root and all
    // descendants must follow subsequent poses in each clone.
    b.nodes[6].removeFromParent()
    let detached = try b.clone()
    let deformed = try #require(detached.nodes[8].children.first as? Mesh)
    let initial = deformed.geometry.data.position(at: 0)
    detached.nodes[6].position.x += 5
    try detached.updateSkins()
    #expect(abs(deformed.geometry.data.position(at: 0).x - initial.x - 5) < 0.001)
    #expect(b.nodes[6].position.x != detached.nodes[6].position.x)
}

@Test @MainActor func cloneUnselectedNodes() async throws {
    let bytes = try changing { $0["scenes"] = [["nodes": [Int]()]] }
    let model = try await GLTFLoader().load(bytes)
    let copy = try model.clone()
    #expect(copy.scene.children.isEmpty)
    #expect(copy.nodes[0] !== model.nodes[0])
    #expect(copy.nodes[1].parent === copy.nodes[0])
    let original = try #require(model.nodes[1].children.first as? Mesh)
    let replica = try #require(copy.nodes[1].children.first as? Mesh)
    #expect(original.geometry === replica.geometry)
    model.scene.add(OrthographicCamera())
    #expect(throws: GLTFError.self) { try model.clone() }
}

@Test @MainActor func indexedFlatNormals() async throws {
    let bytes = try changing(vertices: [
        0,0,0, 0,0,  1,0,0, 1,0,  0,1,0, 0,1,  0,0,1, 1,1
    ]) { document in
        let attributes = ["POSITION": 0, "TEXCOORD_0": 1, "TEXCOORD_1": 1]
        let primitive: [String: Any] = ["attributes": attributes, "indices": 2]
        document["meshes"] = [["primitives": [primitive]]]
    }
    let model = try await GLTFLoader().load(bytes)
    let mesh = try #require(model.nodes[1].children.first as? Mesh)
    let data = mesh.geometry.data
    #expect(data.vertexCount == 6)
    let corners = data.indices.map { data.vertex(at: Int($0)) }
    let folded = Vector3(repeating: -1 / Float(3).squareRoot())
    #expect(corners.prefix(3).allSatisfy { $0.normal == [0, 0, 1] })
    #expect(corners.suffix(3).allSatisfy { $0.normal == folded })
    for (a, b) in [(1, 3), (2, 5)] {
        #expect(corners[a].position == corners[b].position)
        #expect(corners[a].uv == corners[b].uv)
        #expect(corners[a].uv1 == corners[b].uv1)
    }
}

@Test @MainActor func indexedSkinRecomputesFlatNormals() async throws {
    // Two coplanar triangles. Only the fourth vertex follows joint 1.
    var values: [Float] = [0,0,0, 1,0,0, 0,1,0, 1,1,0]
    let indices: [UInt16] = [0,1,2, 1,3,2]
    values += indices.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    values += [0, 0, 0, Float(bitPattern: 1)]
    for _ in 0..<4 { values += [1,0,0,0] }
    let bytes = try changing(vertices: values) { document in
        document["bufferViews"] = [["buffer": 0, "byteLength": values.count * 4]]
        document["images"] = []
        document["textures"] = []
        document["materials"] = []
        let streams: [[String: Any]] = [
            ["bufferView": 0, "count": 4, "type": "VEC3", "componentType": 5126],
            ["bufferView": 0, "count": 6, "type": "SCALAR", "componentType": 5123, "byteOffset": 48],
            ["bufferView": 0, "count": 4, "type": "VEC4", "componentType": 5121, "byteOffset": 60],
            ["bufferView": 0, "count": 4, "type": "VEC4", "componentType": 5126, "byteOffset": 76],
        ]
        document["accessors"] = streams
        let attributes = ["POSITION": 0, "JOINTS_0": 2, "WEIGHTS_0": 3]
        let primitive: [String: Any] = ["attributes": attributes, "indices": 1]
        document["meshes"] = [["primitives": [primitive]]]
        document["nodes"] = [["mesh": 0, "skin": 0], [:], [:]]
        document["scenes"] = [["nodes": [0, 1, 2]]]
        document["skins"] = [["joints": [1, 2]]]
    }
    let model = try await GLTFLoader().load(bytes)
    let mesh = try #require(model.nodes[0].children.first as? Mesh)
    let initial = mesh.geometry.data
    #expect(initial.indices == [0,1,2,3,4,5])
    model.nodes[2].position.z = 1
    try model.updateSkins()
    let folded = mesh.geometry.data
    for i in 0..<6 {
        #expect(initial.vertex(at: i).normal == [0, 0, 1])
        #expect(folded.position(at: i).z == (i == 4 ? 1 : 0))
        #expect(folded.vertex(at: i).normal.z == (i < 3 ? 1 : 1 / Float(3).squareRoot()))
    }
}
