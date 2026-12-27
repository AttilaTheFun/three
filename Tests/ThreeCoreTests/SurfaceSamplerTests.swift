import Testing
import ThreeCore

@Test @MainActor func sampleTorusKnot() throws {
    let geometry = try TorusKnotGeometry(radius: 10, tube: 3, tubularSegments: 100, radialSegments: 16)
    let mesh = Mesh(geometry: geometry, material: MeshBasicMaterial())
    let random = try MeshSurfaceSampler(mesh)
    let weighted = try MeshSurfaceSampler(mesh, weightAttribute: .uv)

    // Three.js r188 MeshSurfaceSampler, using the same three random values
    // in order. The second pair folds across the barycentric diagonal.
    func check(_ sampler: MeshSurfaceSampler, _ values: [Double], _ position: Vector3,
               _ normal: Vector3, _ uv: SIMD2<Float>) {
        var index = 0
        let point = sampler.sample {
            defer { index += 1 }
            return values[index]
        }
        #expect(index == 3)
        let dp = point.position - position, dn = point.normal - normal
        let dt = point.uv - uv
        #expect(dot(dp, dp) < 1e-8)
        #expect(dot(dn, dn) < 1e-8)
        #expect((dt * dt).sum() < 1e-10)
    }
    check(random, [0.4321, 0.2, 0.4], [5.953443, -9.63961, 7.597611],
          [0.396405, -0.20428, 0.89506], [0.414, 0.5875])
    check(weighted, [0.4321, 0.2, 0.4], [-4.164773, 11.287095, -0.252441],
          [0.381614, -0.868789, 0.315557], [0.654, 0.9625])
    check(random, [0.788, 0.82, 0.52], [-8.776829, -4.879254, 4.875706],
          [-0.478791, -0.865414, 0.147707], [0.7748, 0.45875])
    check(weighted, [0.788, 0.82, 0.52], [2.375406, -10.133085, -6.911122],
          [-0.306914, -0.642157, -0.702451], [0.9048, 0.45875])
}

@Test func zeroSurfaceWeights() throws {
    let data = try GeometryData(vertices: [Vertex(.zero), Vertex([1, 0, 0]), Vertex([0, 1, 0]), Vertex([0, -1, 0])],
                                indices: [0, 0, 1, 0, 1, 2, 0, 3, 1])
    let sampler = try MeshSurfaceSampler(data, weights: [0, 0, 0, 1])
    #expect(sampler.sample { 0 }.faceIndex == 2)
    #expect(sampler.sample { 1.0.nextDown }.faceIndex == 2)
    for weights: [Float] in [[1, 1], [0, 0, 0, 0], [-1, 1, 1, 1], [1, .infinity, 1, 1]] {
        #expect(throws: AssetError.self) { _ = try MeshSurfaceSampler(data, weights: weights) }
    }
}
