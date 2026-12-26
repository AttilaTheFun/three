import Testing
import ThreeCore

@Test @MainActor func instanceSnapshots() throws {
    let scene = Scene(), camera = OrthographicCamera()
    camera.position.z = 4
    let batch = try InstancedMesh(geometry: BoxGeometry(), material: MeshLambertMaterial(), count: 2)
    scene.add(batch)
    var matrix = Matrix4()
    matrix.w.x = 4
    try batch.setMatrixAt(0, matrix)
    try batch.setMatrixAt(1, matrix)
    #expect(try SceneSnapshot(scene, camera: camera).prepared().isEmpty)
    matrix.w.x = 0
    try batch.setMatrixAt(1, matrix)
    try batch.setColorAt(1, [1, 0, 0])
    let snapshot = try SceneSnapshot(scene, camera: camera)
    #expect(snapshot.prepared().count == 1)
    #expect(snapshot.packets[0].instances?.last == [1, 0, 0, 1])
    try batch.setColorAt(1, [0, 1, 0])
    #expect(snapshot.packets[0].instances?.last == [1, 0, 0, 1])
    #expect(batch.getColorAt(1) == [0, 1, 0])
    let caster = Raycaster()
    caster.setFromCamera([0.1, 0.2], camera: camera)
    #expect(caster.intersectObject(scene).map(\.instanceId) == [1])
    matrix.x.x = -1
    #expect(throws: AssetError.invalidAttribute("Instance orientation")) { try batch.setMatrixAt(1, matrix) }
    #expect(throws: AssetError.invalidAttribute("Instance index")) { try batch.setColorAt(-1, .zero) }
}

@Test @MainActor func aimingCamera() {
    let camera = PerspectiveCamera()
    for p: Vector3 in [[0, 1, -10], [5, 2, 8], [0, 5, 0], [3, -4, -5]] {
        camera.position = p
        camera.lookAt(.zero)
        camera.updateMatrixWorld()
        #expect(dot(normalized(p), camera.matrixWorld.z.xyz) > 0.99999)
    }
}

@Test @MainActor func activeInstanceCount() throws {
    let batch = try InstancedMesh(geometry: BoxGeometry(), material: MeshBasicMaterial(), count: 2)
    let scene = Scene(), camera = OrthographicCamera(), ray = Raycaster()
    scene.add(batch)
    camera.position.z = 5
    ray.setFromCamera([0.2, 0.1], camera: camera)
    var far = Matrix4()
    far.w.x = 10
    try batch.setMatrixAt(0, far)
    let original = try SceneSnapshot(scene, camera: camera)
    #expect(original.prepared().count == 1)
    batch.count = 1
    #expect(try SceneSnapshot(scene, camera: camera).prepared().isEmpty)
    #expect(ray.intersectObject(scene).isEmpty)
    batch.count = 0
    #expect(batch.capacity == 2)
    try batch.setColorAt(1, [1, 0, 0])
    let empty = try SceneSnapshot(scene, camera: camera)
    #expect(empty.prepared().isEmpty)
    #expect(empty.packets[0].minimum == .zero)
    batch.count = 2
    let current = try SceneSnapshot(scene, camera: camera)
    #expect(current.prepared()[0].instances?.last == [1, 0, 0, 1])
    #expect(ray.intersectObject(scene).map(\.instanceId) == [1])
    #expect(empty.packets[0].instanceCount == 0)
    #expect(original.packets[0].instanceCount == 2)
    #expect(original.packets[0].instances?.last == [1, 1, 1, 1])
}

@Test @MainActor func aimInstanceAlongSurfaceNormal() {
    let parent = Group(), object = Object3D()
    parent.position = [3, 2, 1]
    parent.rotation.y = .pi / 3
    parent.add(object)
    object.position = [0.5, 0, 1]
    for target: Vector3 in [.zero, [1, -1, 0], [8, 8, 0]] {
        object.lookAt(target)
        object.updateMatrixWorld()
        let toward = normalized(target - object.matrixWorld.w.xyz)
        #expect(dot(toward, object.matrixWorld.z.xyz) > 0.99999)
        #expect(abs(object.matrixWorld.determinant3 - 1) < 1e-5)
    }
    let light = DirectionalLight()
    light.position = [0, 3, 0]
    light.lookAt(.zero)
    light.updateMatrixWorld()
    #expect(light.matrixWorld.z.y > 0.99999)
}
