import Testing
import ThreeCore

@Test @MainActor func shadowSelection() throws {
    let scene = Scene(), camera = OrthographicCamera()
    let mesh = Mesh(geometry: BoxGeometry(), material: MeshLambertMaterial())
    mesh.position = [3, 0, -2]
    let sun = DirectionalLight()
    sun.position = [0, 8, 0]
    scene.add(DirectionalLight())
    scene.add(sun)
    scene.add(mesh)

    let original = try SceneSnapshot(scene, camera: camera)
    #expect(original.lighting.shadow == nil)
    sun.castShadow = true
    sun.shadow.normalBias = 0.01
    sun.shadow.bias = -0.001
    mesh.castShadow = true
    mesh.receiveShadow = true
    let frame = try SceneSnapshot(scene, camera: camera)
    let shadow = try #require(frame.lighting.shadow)
    #expect(!shadow.includes(original.packets[0]))
    #expect(frame.prepared().isEmpty)
    #expect(frame.packets[0].receiveShadow)
    #expect(shadow.includes(frame.packets[0]))
    #expect(shadow.lightIndex == 1)
    #expect(shadow.bias == -0.001 && shadow.normalBias == 0.01)

    // X/Y bounds, then the far and near planes of the light.
    sun.shadow.camera.far = 20
    sun.shadow.mapSize = 1024
    sun.shadow.normalBias = 0
    for offset: Vector3 in [[9, 0, 0], [0, 0, 9], [0, -16, 0], [0, 15, 0]] {
        mesh.position = offset
        let next = try SceneSnapshot(scene, camera: camera)
        let moved = try #require(next.lighting.shadow)
        #expect(!moved.includes(next.packets[0]))
        #expect(moved.mapSize == 1024)
    }
    #expect(shadow.includes(frame.packets[0]))
    #expect(shadow.mapSize == 512 && shadow.normalBias == 0.01)
}

@Test @MainActor func invalidShadowSettings() throws {
    let scene = Scene(), camera = PerspectiveCamera(), sun = DirectionalLight()
    scene.add(sun)
    sun.castShadow = true
    sun.shadow.mapSize = 0
    #expect(throws: SceneError.invalidShadow) { try SceneSnapshot(scene, camera: camera) }
    sun.shadow.mapSize = 512
    sun.shadow.camera.far = sun.shadow.camera.near
    #expect(throws: SceneError.invalidShadow) { try SceneSnapshot(scene, camera: camera) }
    sun.shadow.camera.far = 40
    let other = DirectionalLight()
    other.castShadow = true
    scene.add(other)
    #expect(throws: SceneError.invalidShadow) { try SceneSnapshot(scene, camera: camera) }
}

@Test @MainActor func shadowFaceSelection() throws {
    let scene = Scene(), camera = OrthographicCamera()
    let mesh = Mesh(geometry: BoxGeometry(), material: MeshLambertMaterial())
    scene.add(mesh)
    for (side, expected): (Side, Side) in [(.front, .back), (.back, .front), (.double, .double)] {
        mesh.material.side = side
        let frame = try SceneSnapshot(scene, camera: camera)
        #expect(frame.packets[0].shadowSide == expected)
    }
    mesh.material.shadowSide = .front
    let copy = mesh.material.clone()
    #expect(copy.side == .double && copy.shadowSide == .front)
    let frame = try SceneSnapshot(scene, camera: camera)
    #expect(frame.packets[0].shadowSide == .front)
}
