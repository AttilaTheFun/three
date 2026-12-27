public struct Plane: Sendable {
    public let normal: Vector3
    public let constant: Float

    init(_ v: SIMD4<Float>) {
        let length = dot(v.xyz, v.xyz).squareRoot()
        normal = v.xyz / length
        constant = v.w / length
    }

    func intersects(minimum: Vector3, maximum: Vector3) -> Bool {
        let corner = minimum.replacing(with: maximum, where: normal .>= .zero)
        return dot(normal, corner) + constant >= 0
    }
}

public struct Frustum: Sendable {
    public let left, right, bottom, top, near, far: Plane

    public init(_ clip: Matrix4) {
        let x = SIMD4(clip.x.x, clip.y.x, clip.z.x, clip.w.x)
        let y = SIMD4(clip.x.y, clip.y.y, clip.z.y, clip.w.y)
        let z = SIMD4(clip.x.z, clip.y.z, clip.z.z, clip.w.z)
        let w = SIMD4(clip.x.w, clip.y.w, clip.z.w, clip.w.w)
        left = Plane(w + x)
        right = Plane(w - x)
        bottom = Plane(w + y)
        top = Plane(w - y)
        near = Plane(z)
        far = Plane(w - z)
    }

    public func intersects(minimum: Vector3, maximum: Vector3) -> Bool {
        left.intersects(minimum: minimum, maximum: maximum) &&
        right.intersects(minimum: minimum, maximum: maximum) &&
        bottom.intersects(minimum: minimum, maximum: maximum) &&
        top.intersects(minimum: minimum, maximum: maximum) &&
        near.intersects(minimum: minimum, maximum: maximum) &&
        far.intersects(minimum: minimum, maximum: maximum)
    }
}

public struct AssetKey: Hashable, Sendable {
    public let id: UInt64
    public let version: UInt64

    @MainActor init(_ asset: Asset) {
        id = asset.id
        version = asset.version
    }
}

public struct TextureSnapshot: Sendable {
    public let key: AssetKey
    public let width, height: Int
    public let rgba: [UInt8]
    public let colorSpace: ColorSpace
    public let flipY: Bool
    public let sampling: TextureSampling

    @MainActor init(_ texture: Texture) {
        key = AssetKey(texture)
        width = texture.width
        height = texture.height
        rgba = texture.rgba
        colorSpace = texture.colorSpace
        flipY = texture.flipY
        sampling = texture.sampling
    }
}

public struct DrawPacket: Sendable {
    public let id: UInt64
    public let geometryKey, materialKey: AssetKey
    public let geometry: GeometryData
    public let texture: TextureSnapshot?
    /// Backing storage includes inactive records. Only the first
    /// instanceCount transforms and colors participate in this draw.
    public let instances: [SIMD4<Float>]?
    public let instanceCount: Int
    public let minimum, maximum: Vector3
    public let clip: Matrix4
    public let mirrored: Bool
    public let castShadow, receiveShadow: Bool
    public let inverseWorld: Matrix4?
    public let lit, standard, sky: Bool
    public let model: Matrix4
    public let eye: Vector3
    public let emissiveMap: TextureSnapshot?
    public let occlusion: TextureSnapshot?
    public let surface: SIMD4<Float>
    public let emission: Vector3
    public let color: SIMD4<Float>
    public let side, shadowSide: Side
    public let alphaMode: AlphaMode
    public let depthWrite: Bool
    let depth: Float
    let order: Int

    @MainActor init(mesh: Mesh, eye: Vector3, view: Matrix4, projection: Matrix4) {
        id = mesh.id
        castShadow = mesh.castShadow
        receiveShadow = mesh.receiveShadow
        geometryKey = AssetKey(mesh.geometry)
        geometry = mesh.geometry.data
        let material = mesh.material
        materialKey = AssetKey(material)
        texture = material.map.map { TextureSnapshot($0) }
        let modelView = view * mesh.matrixWorld
        clip = projection * modelView
        mirrored = mesh.matrixWorld.determinant3 < 0
        lit = material is MeshLambertMaterial
        let physical = material as? MeshStandardMaterial
        standard = physical != nil
        sky = material is SkyMaterial
        self.eye = eye
        model = mesh.matrixWorld
        emissiveMap = physical?.emissiveMap.map { TextureSnapshot($0) }
        occlusion = physical?.aoMap.map { TextureSnapshot($0) }
        emission = physical?.emissive ?? .zero
        surface = [physical?.metalness ?? 0, physical?.roughness ?? 1, standard ? 1 : (sky ? 2 : 0), (sky && texture != nil) || physical?.aoUsesUV1 == true ? 1 : 0]
        inverseWorld = lit || standard ? mesh.matrixWorld.invertedAffine() : nil
        color = SIMD4(material.color, material.opacity)
        side = material.side
        if let override = material.shadowSide { shadowSide = override }
        else {
            switch material.side {
            case .front: shadowSide = .back
            case .back: shadowSide = .front
            case .double: shadowSide = .double
            }
        }
        alphaMode = material.alphaMode
        depthWrite = material.depthWrite ?? (alphaMode != .blend)
        let batch = mesh as? InstancedMesh
        instances = batch?.records
        instanceCount = batch?.count ?? 1
        (minimum, maximum) = batch?.localBounds() ?? (geometry.minimum, geometry.maximum)
        let center = (minimum + maximum) * 0.5
        depth = -(modelView * SIMD4(center, 1)).z
        order = mesh.renderOrder
    }

    public var visible: Bool {
        instanceCount > 0 && Frustum(clip).intersects(minimum: minimum, maximum: maximum)
    }

    static func precedes(_ a: Self, _ b: Self) -> Bool {
        let transparent = a.alphaMode == .blend
        if transparent != (b.alphaMode == .blend) { return !transparent }
        if a.order != b.order { return a.order < b.order }
        if a.depth != b.depth { return transparent ? a.depth > b.depth : a.depth < b.depth }
        return a.id < b.id
    }
}

/// An invalid camera or shadow projection. Check that the camera transform is invertible,
/// that the projection is finite and that the light and its target have distinct positions.
public enum SceneError: Error, Equatable { case singularCamera, invalidProjection, invalidShadow }

/// Freezes all inputs on the scene writer. The COW arrays retain the precise
/// resource versions until the frame holding this snapshot retires.
public struct SceneSnapshot: Sendable {
    public let packets: [DrawPacket]
    public let lighting: Lighting

    @MainActor public init(_ scene: Scene, camera: Camera) throws {
        scene.updateMatrixWorld()
        camera.updateMatrixWorld()
        guard let view = camera.matrixWorld.invertedAffine() else { throw SceneError.singularCamera }
        let projection = camera.projectionMatrix
        for column in [projection.x, projection.y, projection.z, projection.w] {
            guard (0..<4).allSatisfy({ column[$0].isFinite }) else { throw SceneError.invalidProjection }
        }
        var items = [DrawPacket]()
        var lights = Lighting()
        func visit(_ node: Object3D) throws {
            guard node.visible else { return }
            // A parent outside the camera layers may have a visible child.
            if camera.layers.test(node.layers) {
                if let light = node as? Light { try lights.add(light) }
                if let mesh = node as? Mesh {
                    items.append(DrawPacket(mesh: mesh, eye: camera.matrixWorld.w.xyz, view: view, projection: projection))
                }
            }
            for child in node.children { try visit(child) }
        }
        try visit(scene)
        packets = items
        lighting = lights
    }

    public func prepared() -> [DrawPacket] {
        packets.filter(\.visible).sorted(by: DrawPacket.precedes)
    }
}
