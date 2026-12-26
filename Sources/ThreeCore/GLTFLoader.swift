import Foundation

@MainActor
public struct GLTF {
    public let scene: Scene
    public let nodes: [Object3D]
}

public struct GLTFLoader: Sendable {
    public typealias ImageDecoder = @Sendable (Data, String) throws -> DecodedImage
    private let decodeImage: ImageDecoder

    public init(decodeImage: @escaping ImageDecoder = { data, _ in try DecodedImage(data: data) }) {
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
        func texture(_ map: GLTFDocument.Map) throws -> Texture {
            guard (map.texCoord ?? 0) == 0 else { throw GLTFError.unsupported("Base color UV set") }
            let source = try (doc.textures ?? []).checked(map.index, "texture").source
            if let cached = textures[source] { return cached }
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
                                     colorSpace: .sRGB, flipY: false)
            textures[source] = result
            return result
        }
        var materials: [Material] = []
        for input in doc.materials ?? [] {
            try Task.checkCancellation()
            let pbr = input.pbrMetallicRoughness
            let color = pbr?.baseColorFactor ?? [1, 1, 1, 1]
            guard color.count == 4 else { throw GLTFError.malformed("Base color") }
            let map = try pbr?.baseColorTexture.map(texture)
            let material = MeshBasicMaterial(color: [color[0], color[1], color[2]], map: map)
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
        var cache: [Int: [(Geometry, Material)]] = [:]
        for (i, node) in descriptions.enumerated() {
            try Task.checkCancellation()
            guard node.skin == nil else { throw GLTFError.unsupported("Skinned node") }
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
            for (geometry, material) in cache[index] ?? [] {
                nodes[i].add(Mesh(geometry: geometry, material: material))
            }
        }
        try Task.checkCancellation()
        return GLTF(scene: scene, nodes: nodes)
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
        guard (p.mode ?? 4) == 4, let index = p.indices else { throw GLTFError.unsupported("Expected indexed triangles") }
        guard p.targets == nil else { throw GLTFError.unsupported("Morph targets") }
        guard let position = p.attributes["POSITION"] else { throw GLTFError.malformed("POSITION") }
        let positions = try stream(position, "VEC3")
        let indices = try stream(index, "SCALAR", unsigned: true)
        let normals = try p.attributes["NORMAL"].map { try stream($0, "VEC3", count: positions.count) }
        let uv = try p.attributes["TEXCOORD_0"].map { try stream($0, "VEC2", count: positions.count) }
        let uv1 = try p.attributes["TEXCOORD_1"].map { try stream($0, "VEC2", count: positions.count) }
        guard positions.count <= 2_000_000, indices.count <= 6_000_000 else {
            throw GLTFError.unsupported("Primitive size")
        }
        return try bytes.withUnsafeBytes { buffer in
            let vertices = try (0..<positions.count).map { i in
                if i.isMultiple(of: 4096) { try Task.checkCancellation() }
                return Vertex(positions.vector3(buffer, i), normal: normals?.vector3(buffer, i) ?? [0, 0, 1],
                              uv: uv?.vector2(buffer, i) ?? .zero, uv1: uv1?.vector2(buffer, i))
            }
            let list = (0..<indices.count).map { indices.uint(buffer, $0) }
            do { return try GeometryData(vertices: vertices, indices: list) }
            catch { throw GLTFError.malformed("Geometry: \(error)") }
        }
    }
}
