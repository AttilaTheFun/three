import Testing
import ThreeCore

@Test func projectionDepth() {
    for matrix in [
        Matrix4.perspective(left: -2, right: 2, bottom: -1, top: 1, near: 1, far: 10),
        Matrix4.orthographic(left: -2, right: 2, bottom: -1, top: 1, near: 1, far: 10),
    ] {
        let near = matrix * [2, 1, -1, 1]
        let far = matrix * [0, 0, -10, 1]
        #expect(near == [1, 1, 0, 1])
        #expect(abs(far.z / far.w - 1) < 0.00001)
    }
}

@Test func parentTransformAppliesLast() {
    var parent = Matrix4(), local = Matrix4()
    parent.x.x = -2
    local.w.x = 3
    #expect((parent * local) * [1, 0, 0, 1] == [-8, 0, 0, 1])
}
