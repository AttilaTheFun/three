@MainActor
struct Skin {
    struct Weight {
        let indices: SIMD4<UInt32>
        let values: SIMD4<Float>
    }
    let mesh: Mesh
    let bind: GeometryData
    let joints: [Object3D]
    let inverseBind: [Matrix4]
    let weights: [Weight]
    let generateFaceNormals: Bool

    func update() throws {
        guard let inverse = mesh.matrixWorld.invertedAffine() else { throw GLTFError.malformed("Skin transform") }
        let palette = joints.indices.map { inverse * joints[$0].matrixWorld * inverseBind[$0] }
        var vertices: [Vertex] = []
        vertices.reserveCapacity(bind.vertexCount)
        for i in 0..<bind.vertexCount {
            let offset = i * 10, w = weights[i], data = bind.packed
            let position = SIMD4(bind.position(at: i), 1)
            let normal = SIMD4<Float>(data[offset+3], data[offset+4], data[offset+5], 0)
            var p = SIMD4<Float>.zero, n = SIMD4<Float>.zero
            for lane in 0..<4 where w.values[lane] != 0 {
                let matrix = palette[Int(w.indices[lane])]
                p += (matrix * position) * w.values[lane]
                if !generateFaceNormals { n += (matrix * normal) * w.values[lane] }
            }
            vertices.append(Vertex(p.xyz, normal: generateFaceNormals ? normal.xyz : normalized(n.xyz),
                                   uv: [data[offset+6], data[offset+7]], uv1: [data[offset+8], data[offset+9]]))
        }
        if generateFaceNormals { try Vertex.setFaceNormals(&vertices) }
        mesh.geometry.data = try GeometryData(vertices: vertices, indices: bind.indices)
    }
}

extension GLB {
    @MainActor func skin(_ index: Int, primitive: GLTFDocument.Primitive,
                         nodes: [Object3D], mesh: Mesh) throws -> Skin {
        let skin = try (document.skins ?? []).checked(index, "skin")
        let joints = try skin.joints.map { try nodes.checked($0, "joint") }
        let bind = mesh.geometry.data
        guard let jointIndex = primitive.attributes["JOINTS_0"], let weightIndex = primitive.attributes["WEIGHTS_0"],
              primitive.attributes["JOINTS_1"] == nil else { throw GLTFError.unsupported("Expected four skin weights") }
        let flat = primitive.attributes["NORMAL"] == nil
        let corners = try flat ? primitive.indices.map { try stream($0, "SCALAR", unsigned: true) } : nil
        guard let position = primitive.attributes["POSITION"] else { throw GLTFError.malformed("POSITION") }
        let count = try stream(position, "VEC3").count
        let indices = try stream(jointIndex, "VEC4", unsigned: true, count: count)
        let weights = try stream(weightIndex, "VEC4", count: count)
        let matrices = try skin.inverseBindMatrices.map { try stream($0, "MAT4", count: joints.count) }
        return try bytes.withUnsafeBytes { buffer in
            let inverse = joints.indices.map { i -> Matrix4 in
                guard let matrices else { return Matrix4() }
                return Matrix4(matrices.vector4(buffer,i), matrices.vector4(buffer,i,4),
                               matrices.vector4(buffer,i,8), matrices.vector4(buffer,i,12))
            }
            let entries = try (0..<bind.vertexCount).map { corner -> Skin.Weight in
                if corner.isMultiple(of: 4096) { try Task.checkCancellation() }
                let i = corners.map { Int($0.uint(buffer, corner)) } ?? corner
                guard i < count else { throw GLTFError.malformed("Skin vertex index") }
                var joint = SIMD4<UInt32>.zero
                for lane in 0..<4 {
                    joint[lane] = indices.uint(buffer, i, lane)
                    guard joint[lane] < joints.count else { throw GLTFError.malformed("Joint index") }
                }
                let w = weights.vector4(buffer, i)
                guard w.sum().isFinite, w.sum() > 0 else { throw GLTFError.malformed("Skin weights") }
                return .init(indices: joint, values: w / w.sum())
            }
            return Skin(mesh: mesh, bind: bind, joints: joints, inverseBind: inverse,
                        weights: entries, generateFaceNormals: flat)
        }
    }
}
