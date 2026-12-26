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
