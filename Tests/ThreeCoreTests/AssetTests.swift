import Testing
import ThreeCore

@Test @MainActor func boxLayoutAndWinding() {
    let box = BoxGeometry(2, 4, 6).data
    #expect(box.vertexCount == 24)
    #expect(box.indices.count == 36)
    #expect(box.minimum == [-1, -2, -3])
    #expect(box.maximum == [1, 2, 3])
    #expect(box.packed.withUnsafeBytes { $0.count } == 24 * GeometryData.stride)
    #expect(GeometryData.attributes.map(\.offset) == [0, 12, 24, 32])
    #expect(Array(box.packed.prefix(10)) == [1, 2, 3, 1, 0, 0, 0, 1, 0, 1])
    for i in stride(from: 0, to: 36, by: 3) {
        let a = box.position(at: Int(box.indices[i]))
        let b = box.position(at: Int(box.indices[i+1]))
        let c = box.position(at: Int(box.indices[i+2]))
        #expect(dot(a, cross(b-a, c-a)) > 0)
    }
}

@Test func invalidGeometry() {
    let vertices = [Vertex(.zero)]
    #expect(throws: AssetError.invalidIndex(.max)) {
        try GeometryData(vertices: vertices, indices: [0, 0, .max])
    }
    #expect(throws: AssetError.incompleteTriangles) {
        try GeometryData(vertices: vertices, indices: [0, 0])
    }
}

@Test @MainActor func sharedAssetSnapshots() throws {
    let scene = Scene(), camera = PerspectiveCamera()
    camera.position.z = 3
    let map = try Texture(width: 1, height: 1, rgba: [10, 20, 30, 255])
    let material = MeshBasicMaterial(map: map)
    let box = BoxGeometry()
    let a = Mesh(geometry: box, material: material)
    let b = Mesh(geometry: box, material: material)
    scene.add(a)
    scene.add(b)
    let old = try SceneSnapshot(scene, camera: camera)
    b.material = material.clone()
    b.material.map = map.clone()
    try map.replace(rgba: [255, 0, 0, 255])
    let new = try SceneSnapshot(scene, camera: camera)
    #expect(old.packets[0].texture?.rgba == [10, 20, 30, 255])
    #expect(old.packets[0].texture?.key != new.packets[0].texture?.key)
    #expect(new.packets[1].texture?.rgba == [10, 20, 30, 255])
    #expect(new.packets[0].geometryKey == new.packets[1].geometryKey)
}

@Test @MainActor func cullingAndBlending() throws {
    let scene = Scene(), camera = PerspectiveCamera()
    let box = BoxGeometry()
    func object(_ z: Float, alpha: AlphaMode) -> Mesh {
        let mesh = Mesh(geometry: box, material: MeshBasicMaterial())
        mesh.material.alphaMode = alpha
        mesh.position.z = z
        scene.add(mesh)
        return mesh
    }
    let first = object(-2, alpha: .blend)
    let last = object(-4, alpha: .blend)
    let solid = object(-9, alpha: .mask(cutoff: 0.5))
    let outside = object(-3, alpha: .opaque)
    outside.position.x = 20
    _ = object(3, alpha: .opaque)
    let visible = try SceneSnapshot(scene, camera: camera).prepared()
    #expect(visible.map(\.id) == [solid.id, last.id, first.id])
    #expect(visible.map(\.depthWrite) == [true, false, false])
    last.renderOrder = 1
    first.scale.x = -1
    let edited = try SceneSnapshot(scene, camera: camera).prepared()
    #expect(edited.map(\.id) == [solid.id, first.id, last.id])
    #expect(edited[1].mirrored)
}
