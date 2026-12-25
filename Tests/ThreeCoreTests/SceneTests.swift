import Testing
import ThreeCore

@Test @MainActor func hierarchyAndWriteback() {
    let root = Scene(), a = Group(), b = Group(), item = Object3D()
    root.add(a)
    root.add(b)
    a.add(item)
    a.position.x = 2
    b.position.x = 6
    item.position.z = 3
    root.updateMatrixWorld()
    #expect(item.matrixWorld.w == [2, 0, 3, 1])
    let revision = item.worldRevision
    root.updateMatrixWorld()
    #expect(item.worldRevision == revision)
    #expect(!item.add(root))
    #expect(item.parent === a && root.parent == nil)
    b.add(item)
    root.updateMatrixWorld()
    #expect(a.children.isEmpty)
    #expect(item.matrixWorld.w == [6, 0, 3, 1])
    b.scale.z = -2
    item.updateMatrixWorld()
    #expect(item.matrixWorld.w == [6, 0, -6, 1])
    #expect(item.matrixWorld.determinant3 < 0)
    item.removeFromParent()
    item.updateMatrixWorld()
    #expect(item.matrixWorld.w == [0, 0, 3, 1])
}

@Test @MainActor func eulerWriteback() {
    let item = Object3D()
    item.rotation = Euler(8, 0.4, 0.2, order: .yxz)
    item.rotation.z += 1
    #expect(item.rotation.x == 8)
    let q = item.quaternion
    item.quaternion = q
    #expect(item.rotation.order == .yxz)
    let restored = Quaternion(item.rotation)
    let delta = restored.matrix.x - q.matrix.x
    #expect((delta * delta).sum() < 0.000001)
}

@Test(arguments: Euler.Order.allCases)
func rotationsRoundTrip(order: Euler.Order) {
    for angles in [Euler(0.4, -1, 2, order: order), Euler(0.2, .pi/2, 0.1, order: order)] {
        let q = Quaternion(angles).normalized()
        let p = Quaternion(Euler(q, order: order))
        let a = SIMD4(q.x, q.y, q.z, q.w)
        let b = SIMD4(p.x, p.y, p.z, p.w)
        #expect(abs(abs((a * b).sum()) - 1) < 0.00001)
    }
}

@Test func invertedTransform() throws {
    let m = Matrix4(position: [2, 4, 8], quaternion: Quaternion(Euler(0.4, 0.6, -1)), scale: [-2, 1, 3])
    let inverse = try #require(m.invertedAffine())
    let p: SIMD4<Float> = [1, 2, -3, 1]
    let difference = inverse * (m * p) - p
    #expect((difference * difference).sum() < 0.000001)
}

@Test @MainActor func projectionInvalidates() {
    let camera = PerspectiveCamera(fov: 90)
    let before = camera.projectionMatrix
    camera.aspect = 2
    #expect(camera.projectionMatrix.x.x == before.x.x / 2)
    let ortho = OrthographicCamera()
    #expect(ortho.projectionMatrix.y.y == 1)
    ortho.zoom = 3
    #expect(ortho.projectionMatrix.y.y == 3)
}
