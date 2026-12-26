import Testing
@testable import Gallery

/// Reference values from Three.js r188 with ImprovedNoise z = 12.34,
/// the original camera and a square viewport.
@Test @MainActor func terrainRaycast() throws {
    let demo = try TerrainDemo()
    let data = demo.terrain.geometry.data
    #expect(data.vertexCount == 65536)
    #expect(data.indices.count == 130050 * 3)
    let totalHeight = (0..<data.vertexCount).reduce(0) { $0 + Int(data.position(at: $1).y) }
    #expect(totalHeight == 33290280)

    func check(_ actual: SIMD3<Float>, _ expected: SIMD3<Float>, tolerance: Float) {
        let delta = actual - expected
        #expect((delta * delta).sum() < tolerance * tolerance)
    }
    check(demo.marker.position, [-290, 250, 0], tolerance: 0.01)
    demo.pick([0, 3])
    #expect(!demo.marker.visible)
    // Four front-facing intersections. The marker should sit on the closest ridge.
    demo.pick([0.75, 0.6])
    #expect(demo.marker.visible)
    check(demo.marker.position, [-2149.18884, 525.85324, -1887.12842], tolerance: 0.01)
    let up = demo.marker.quaternion.matrix.y
    check([up.x, up.y, up.z], [0.231556, 0.681044, -0.694666], tolerance: 0.0001)
}

@Test @MainActor func resetTerrainCamera() throws {
    let demo = try TerrainDemo()
    let eye = demo.camera.position
    let position = demo.marker.position
    demo.orbit([90, -30], ended: true)
    demo.magnify(1.25, ended: true)
    #expect(demo.camera.position != eye)
    demo.reset()
    #expect(demo.camera.position == eye)
    #expect(demo.marker.visible)
    #expect(demo.marker.position == position)
}
