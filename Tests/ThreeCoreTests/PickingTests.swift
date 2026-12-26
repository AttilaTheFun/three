import Testing
import ThreeCore

@Test @MainActor func pickMirroredMesh() throws {
    let scene = Scene(), group = Group(), inner = Group()
    scene.add(group)
    group.add(inner)
    group.position.x = 0.25
    inner.scale = [-0.5, 1, 2]
    let mesh = Mesh(geometry: BoxGeometry(), material: MeshBasicMaterial())
    inner.add(mesh)
    let camera = OrthographicCamera()
    camera.position.z = 3
    let caster = Raycaster()
    caster.setFromCamera([0.375, 0], camera: camera)
    #expect(caster.intersectObject(scene, recursive: false).isEmpty)
    let hit = try #require(caster.intersectObject(scene).first)
    #expect(hit.object.id == mesh.id)
    #expect(hit.distance == 2)
    #expect(hit.point == [0.375, 0, 1])
    #expect(hit.uv == [0.25, 0.5])
    mesh.material.side = .back
    #expect(caster.intersectObject(mesh).map(\.distance) == [4])
    mesh.material.side = .double
    #expect(caster.intersectObject(mesh).map(\.distance) == [2, 4])
    caster.near = 2.5
    caster.far = 3.5
    #expect(caster.intersectObject(mesh).isEmpty)
    inner.scale.z = 0
    caster.near = 0
    #expect(caster.intersectObject(mesh).isEmpty)
}

@Test @MainActor func pickPerspective() throws {
    let camera = PerspectiveCamera(fov: 90)
    camera.position.z = 3
    let mesh = Mesh(geometry: BoxGeometry(), material: MeshBasicMaterial())
    mesh.position.x = 1.25
    let caster = Raycaster()
    caster.setFromCamera([0.5, 0.1], camera: camera)
    let hit = try #require(caster.intersectObject(mesh).first)
    #expect(abs(hit.point.x - 1.25) < 0.0001)
    #expect(abs(hit.point.y - 0.25) < 0.0001)
    #expect(abs(hit.point.z - 0.5) < 0.0001)
}

@Test @MainActor func lightSnapshot() throws {
    let scene = Scene(), group = Group()
    let sun = DirectionalLight(color: [1, 0, 0], intensity: 2)
    sun.position = [1, 0, 0]
    group.position = [-1, 0, 2]
    group.add(sun)
    scene.add(group)
    scene.add(AmbientLight(intensity: 0.25))
    scene.add(AmbientLight(intensity: 0.5))
    let light = try SceneSnapshot(scene, camera: PerspectiveCamera()).lighting
    #expect(light.first.direction == [0, 0, 1])
    #expect(light.first.irradiance == [2, 0, 0])
    #expect(light.ambient == [0.75, 0.75, 0.75])
    group.visible = false
    #expect(try SceneSnapshot(scene, camera: PerspectiveCamera()).lighting.directionalCount == 0)
    #expect(MeshLambertMaterial().clone() is MeshLambertMaterial)
}

@Test @MainActor func textureDefaults() throws {
    let bytes: [UInt8] = [64, 128, 255, 255]
    let raw = try Texture(width: 1, height: 1, rgba: bytes)
    #expect(!raw.flipY)
    #expect(raw.colorSpace == .linear)
    let image = try Texture.image(width: 1, height: 1, rgba: bytes)
    #expect(image.flipY)
    #expect(image.colorSpace == .sRGB)
}
