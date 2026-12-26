import Testing
import ThreeCore

/// Samples from three.js r188 webgl_materials_envmaps_hdr, before rotation.
@Test @MainActor func torusKnotSamples() throws {
    let knot = try TorusKnotGeometry(radius: 18, tube: 8, tubularSegments: 150, radialSegments: 20)
    let data = knot.data
    #expect(data.vertexCount == 3171 && data.indices.count == 18000)
    #expect(Array(data.indices.prefix(6)) == [0, 21, 1, 21, 22, 1])
    func close(_ value: Vector3, _ expected: Vector3) {
        let delta = value - expected
        #expect(dot(delta, delta) < 1e-9)
    }
    close(data.position(at: 0), [19.000244, -0.05599903, -0.02799998])
    close(data.position(at: 5), [27, 3.5777564, -7.1553936])
    close(data.position(at: 1057), [-13.315883, -28.918547, -5.772377])
    close(data.position(at: 3170), data.position(at: 0))
    let i = 1057 * 10 + 3
    close([data.packed[i], data.packed[i+1], data.packed[i+2]], [0.02301468, -0.69198269, -0.72154713])
    #expect(data.packed[31706] == 1 && data.packed[31707] == 1)

    let mesh = Mesh(geometry: knot, material: MeshStandardMaterial())
    let camera = PerspectiveCamera(fov: 40, aspect: 4.0/3.0, near: 1, far: 1000)
    camera.position.z = 120
    let ray = Raycaster()
    ray.setFromCamera([0, 0], camera: camera)
    #expect(ray.intersectObject(mesh).isEmpty)
    ray.setFromCamera([-0.2, 0], camera: camera)
    let hits = ray.intersectObject(mesh)
    #expect(hits.map(\.faceIndex) == [4631, 1275])
    let first = try #require(hits.first)
    #expect(abs(first.distance - 106.31724) < 0.001)
}

@Test @MainActor func knotDimensions() throws {
    let other = try TorusKnotGeometry(tubularSegments: 8, radialSegments: 4, p: 3, q: 2)
    let delta = other.data.position(at: 5) - Vector3(-0.38973278, 0.55081391, 0.31332844)
    #expect(dot(delta, delta) < 1e-9)
    #expect(throws: AssetError.invalidDimension) { try TorusKnotGeometry(p: 0) }
    #expect(throws: AssetError.invalidDimension) { try TorusKnotGeometry(tube: .nan) }
    #expect(throws: AssetError.invalidDimension) { try TorusKnotGeometry(radialSegments: 2) }
    #expect(throws: AssetError.sizeOverflow) { try TorusKnotGeometry(tubularSegments: Int.max) }
}
