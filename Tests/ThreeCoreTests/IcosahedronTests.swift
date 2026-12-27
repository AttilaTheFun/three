import Testing
import ThreeCore

/// Samples from three.js r188 IcosahedronGeometry and Raycaster.
@Test @MainActor func icosahedronSamples() throws {
    let flat = try IcosahedronGeometry().data
    #expect(flat.vertexCount == 60 && flat.indices.count == 60)
    #expect(abs(flat.packed[3] + 0.5773503) < 1e-6)
    #expect(flat.packed[3...5].elementsEqual(flat.packed[13...15]))
    #expect(abs(flat.packed[426] - 1.0881041) < 1e-6)

    let geometry = try IcosahedronGeometry(detail: 15)
    let data = geometry.data
    #expect(data.vertexCount == 15360 && data.indices.count == 15360)
    let expected = Vector3(-0.6774662, 0.1141901, 0.7266362)
    let delta = data.position(at: 4761) - expected
    #expect(dot(delta, delta) < 1e-10)
    #expect(abs(data.packed[47613] - expected.x) < 1e-6)
    #expect(abs(data.packed[12946] - 0.5798003) < 1e-6)
    #expect(abs(data.packed[13466] - 0.9201997) < 1e-6)
    #expect(data.packed[13467] == 1)
    let mesh = Mesh(geometry: geometry, material: MeshStandardMaterial())
    let hits = Raycaster(origin: [0.2, 0.3, 3]).intersectObject(mesh)
    #expect(hits.count == 1)
    let hit = try #require(hits.first)
    #expect(hit.faceIndex == 4066)
    #expect(abs(hit.distance - 2.068155) < 0.00001)
    #expect(abs(hit.uv.x - 0.7836568) < 0.00001)
    #expect(abs(hit.uv.y - 0.5970388) < 0.00001)
}

@Test @MainActor func icosahedronDimensions() throws {
    let data = try IcosahedronGeometry(radius: 2, detail: 1).data
    #expect(data.vertexCount == 240)
    let p = data.position(at: 0)
    #expect(abs(dot(p, p) - 4) < 0.00001)
    #expect(throws: AssetError.invalidDimension) { try IcosahedronGeometry(detail: -1) }
    #expect(throws: AssetError.invalidDimension) { try IcosahedronGeometry(radius: .infinity) }
    #expect(throws: AssetError.sizeOverflow) { try IcosahedronGeometry(detail: .max) }
}
