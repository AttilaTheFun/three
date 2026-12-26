import Foundation

/// A loaded model with a scene, its nodes and any animation clips. Render the scene directly or
/// add it to another scene as a child.
@MainActor
public struct GLTF {
    public let scene: Scene
    public let nodes: [Object3D]
    public let animations: [AnimationClip]
    let skins: [Skin]

    /// Rebuild deformed vertices after manually posing joints. AnimationMixer
    /// already does this when it samples a clip.
    public func updateSkins() throws {
        guard !skins.isEmpty else { return }
        scene.updateMatrixWorld()
        // Animation tracks can target joints outside the selected scene.
        for node in nodes where node.parent == nil { node.updateMatrixWorld() }
        for skin in skins { try skin.update() }
    }
}

/// Builds a scene from binary glTF data with embedded assets. Use try await
/// GLTFLoader().load(data) for base colors or select .metallicRoughness for physically based
/// shading.
public struct GLTFLoader: Sendable {
    public typealias ImageDecoder = @Sendable (Data, String) throws -> DecodedImage
    public enum Shading: Sendable { case baseColor, metallicRoughness }
    private let shading: Shading
    private let decodeImage: ImageDecoder

    public init(shading: Shading = .baseColor, decodeImage: @escaping ImageDecoder = { data, _ in try DecodedImage(data: data) }) {
        self.shading = shading
        self.decodeImage = decodeImage
    }

    /// The host resolves the file. Loading never follows an asset's URI.
    @MainActor public func load(_ data: Data) async throws -> GLTF {
        try Task.checkCancellation()
        let file = try GLB(data)
        let doc = file.document
        let root = try (doc.scenes ?? []).checked(doc.scene ?? 0, "scene")
        let scene = Scene()
        scene.name = root.name ?? ""
        let descriptions = doc.nodes ?? []
        let nodes: [Object3D] = try descriptions.map { node in
            let group = Group()
            group.name = node.name ?? ""
            try apply(node, to: group)
            return group
        }
        var parents = Set<Int>()
        for (i, node) in descriptions.enumerated() {
            for child in node.children ?? [] {
                let object = try nodes.checked(child, "child node")
                guard parents.insert(child).inserted, nodes[i].add(object) else {
                    throw GLTFError.malformed("Cyclic or multiply parented node")
                }
            }
        }
        for index in root.nodes ?? [] {
            let object = try nodes.checked(index, "scene root")
            guard parents.insert(index).inserted else { throw GLTFError.malformed("Repeated scene root") }
            scene.add(object)
        }
        var textures: [Int: Texture] = [:]
        var dataMaps: [Int: Texture] = [:]
        func texture(_ map: GLTFDocument.Map, linear: Bool = false) throws -> Texture {
            guard (0...(linear ? 1 : 0)).contains(map.texCoord ?? 0) else { throw GLTFError.unsupported("Texture UV set") }
            if let cached = linear ? dataMaps[map.index] : textures[map.index] { return cached }
            let description = try (doc.textures ?? []).checked(map.index, "texture")
            let source = description.source
            let image = try (doc.images ?? []).checked(source, "image")
            guard image.uri == nil, let index = image.bufferView,
                  let type = image.mimeType, ["image/png", "image/jpeg"].contains(type)
            else { throw GLTFError.unsupported("Expected embedded PNG or JPEG") }
            let (range, _) = try file.view(index)
            let decoded: DecodedImage
            do { decoded = try decodeImage(file.bytes.subdata(in: range), type) }
            catch is CancellationError { throw CancellationError() }
            catch { throw GLTFError.image(source) }
            let result = try Texture(width: decoded.width, height: decoded.height, rgba: decoded.pixels,
                                     colorSpace: linear ? .linear : .sRGB, flipY: false)
            if let sampler = description.sampler {
                result.sampling = try (doc.samplers ?? []).checked(sampler, "sampler").sampling()
            } else {
                result.sampling = TextureSampling(wrapS: .repeatUV, wrapT: .repeatUV, mip: .linear)
            }
            if linear { dataMaps[map.index] = result } else { textures[map.index] = result }
            return result
        }
        var materials: [Material] = []
        for input in doc.materials ?? [] {
            try Task.checkCancellation()
            let pbr = input.pbrMetallicRoughness
            let color = pbr?.baseColorFactor ?? [1, 1, 1, 1]
            guard color.count == 4 else { throw GLTFError.malformed("Base color") }
            let map = try pbr?.baseColorTexture.map { try texture($0) }
            let base = Vector3(color[0], color[1], color[2])
            let material: Material
            if shading == .metallicRoughness {
                let physical = MeshStandardMaterial(color: base, map: map)
                physical.roughness = pbr?.roughnessFactor ?? 1
                physical.metalness = pbr?.metallicFactor ?? 1
                physical.emissiveMap = try input.emissiveTexture.map { try texture($0) }
                physical.aoMap = try input.occlusionTexture.map { try texture($0, linear: true) }
                physical.aoUsesUV1 = input.occlusionTexture?.texCoord == 1
                let e = input.emissiveFactor ?? [0, 0, 0]
                guard e.count == 3 else { throw GLTFError.malformed("Emissive factor") }
                physical.emissive = [e[0], e[1], e[2]]
                material = physical
            } else {
                material = MeshBasicMaterial(color: base, map: map)
            }
            material.opacity = color[3]
            material.side = input.doubleSided == true ? .double : .front
            switch input.alphaMode ?? "OPAQUE" {
            case "MASK": material.alphaMode = .mask(cutoff: input.alphaCutoff ?? 0.5)
            case "BLEND": material.alphaMode = .blend
            case "OPAQUE": break
            default: throw GLTFError.malformed("Alpha mode")
            }
            materials.append(material)
        }
        let fallback = MeshBasicMaterial()
        var skins = [Skin]()
        var cache: [Int: [(Geometry, Material)]] = [:]
        for (i, node) in descriptions.enumerated() {
            try Task.checkCancellation()
            if i.isMultiple(of: 32) { await Task.yield() }
            guard let index = node.mesh else { continue }
            if cache[index] == nil {
                let mesh = try (doc.meshes ?? []).checked(index, "mesh")
                guard !mesh.primitives.isEmpty else { throw GLTFError.malformed("Empty mesh") }
                cache[index] = try mesh.primitives.map { primitive in
                    let material = try primitive.material.map { try materials.checked($0, "material") } ?? fallback
                    guard material.map == nil || primitive.attributes["TEXCOORD_0"] != nil else {
                        throw GLTFError.malformed("Missing texture coordinates")
                    }
                    return (Geometry(try file.geometry(primitive)), material)
                }
            }
            for (part, pair) in (cache[index] ?? []).enumerated() {
                let mesh = Mesh(geometry: node.skin == nil ? pair.0 : pair.0.clone(), material: pair.1)
                nodes[i].add(mesh)
                if let skin = node.skin, let primitive = doc.meshes?[index].primitives[part] {
                    skins.append(try file.skin(skin, primitive: primitive, nodes: nodes, mesh: mesh))
                }
            }
        }
        try Task.checkCancellation()
        let result = try GLTF(scene: scene, nodes: nodes, animations: file.animationClips(nodeCount: nodes.count), skins: skins)
        try result.updateSkins()
        return result
    }

    @MainActor private func apply(_ description: GLTFDocument.Node, to object: Object3D) throws {
        if let m = description.matrix {
            guard m.count == 16, m[3] == 0, m[7] == 0, m[11] == 0, m[15] == 1,
                  description.translation == nil, description.rotation == nil, description.scale == nil
            else { throw GLTFError.malformed("Node matrix") }
            var x = Vector3(m[0], m[1], m[2]), y = Vector3(m[4], m[5], m[6]), z = Vector3(m[8], m[9], m[10])
            let sign: Float = dot(x, cross(y, z)) < 0 ? -1 : 1
            let scale = Vector3(dot(x,x).squareRoot() * sign, dot(y,y).squareRoot(), dot(z,z).squareRoot())
            guard scale.x != 0, scale.y != 0, scale.z != 0 else { throw GLTFError.unsupported("Singular matrix") }
            x /= scale.x
            y /= scale.y
            z /= scale.z
            guard max(abs(dot(x,y)), abs(dot(y,z)), abs(dot(x,z))) < 0.0001 else {
                throw GLTFError.unsupported("Sheared node")
            }
            object.position = [m[12], m[13], m[14]]
            object.scale = scale
            object.quaternion = Quaternion(rotationMatrix: Matrix4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0)))
            return
        }
        let t = description.translation ?? [0, 0, 0], s = description.scale ?? [1, 1, 1]
        let q = description.rotation ?? [0, 0, 0, 1]
        guard t.count == 3, s.count == 3, q.count == 4 else { throw GLTFError.malformed("Node transform") }
        object.position = [t[0], t[1], t[2]]
        object.scale = [s[0], s[1], s[2]]
        object.quaternion = Quaternion(q[0], q[1], q[2], q[3]).normalized()
    }
}

extension GLB {
    func geometry(_ p: GLTFDocument.Primitive) throws -> GeometryData {
        guard (p.mode ?? 4) == 4 else { throw GLTFError.unsupported("Expected triangles") }
        guard p.targets == nil else { throw GLTFError.unsupported("Morph targets") }
        guard let position = p.attributes["POSITION"] else { throw GLTFError.malformed("POSITION") }
        let positions = try stream(position, "VEC3")
        let indices = try p.indices.map { try stream($0, "SCALAR", unsigned: true) }
        let indexCount = indices?.count ?? positions.count
        let normals = try p.attributes["NORMAL"].map { try stream($0, "VEC3", count: positions.count) }
        let uv = try p.attributes["TEXCOORD_0"].map { try stream($0, "VEC2", count: positions.count) }
        let uv1 = try p.attributes["TEXCOORD_1"].map { try stream($0, "VEC2", count: positions.count) }
        guard positions.count <= 2_000_000, indexCount <= 6_000_000 else {
            throw GLTFError.unsupported("Primitive size")
        }
        return try bytes.withUnsafeBytes { buffer in
            var vertices = try (0..<positions.count).map { i in
                if i.isMultiple(of: 4096) { try Task.checkCancellation() }
                return Vertex(positions.vector3(buffer, i), normal: normals?.vector3(buffer, i) ?? [0, 0, 1],
                              uv: uv?.vector2(buffer, i) ?? .zero, uv1: uv1?.vector2(buffer, i))
            }
            var list = try (0..<indexCount).map { i in
                if i.isMultiple(of: 4096) { try Task.checkCancellation() }
                let index = indices?.uint(buffer, i) ?? UInt32(i)
                guard index < positions.count else { throw GLTFError.malformed("Vertex index") }
                return index
            }
            if normals == nil {
                if indices == nil {
                    try Vertex.setFaceNormals(&vertices)
                } else if p.attributes["JOINTS_0"] != nil {
                    // Faces that are coplanar at rest can fold at a joint.
                    // Expand their weights in the same corner order in skin().
                    vertices = list.map { vertices[Int($0)] }
                    list = vertices.indices.map(UInt32.init)
                    try Vertex.setFaceNormals(&vertices)
                } else {
                    try Vertex.setIndexedFaceNormals(&vertices, indices: &list)
                }
            }
            do { return try GeometryData(vertices: vertices, indices: list) }
            catch { throw GLTFError.malformed("Geometry: \(error)") }
        }
    }
}
