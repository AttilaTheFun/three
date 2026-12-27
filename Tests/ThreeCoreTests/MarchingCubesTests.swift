import Foundation
import Testing
import ThreeCore

@Test func marchingCubesReference() throws {
    // Pinned three.js r188 webgl_marchingcubes at three simulation times.
    var volume = try MarchingCubes(resolution: 48)
    let strength = 1.2 / ((sqrt(10.0) - 1) / 4 + 1)
    for (t, vertices, triangles) in [(0.0, 5392, 10586), (0.5, 5356, 10522), (1.5, 5476, 10754)] {
        volume.reset()
        for j in 0..<10 {
            let i = Double(j)
            let x = sin(i + 1.26 * t * (1.03 + 0.5 * cos(0.21 * i))) * 0.27 + 0.5
            let y = abs(cos(i + 1.12 * t * cos(1.22 + 0.1424 * i))) * 0.77
            let z = cos(i + 1.32 * t * 0.1 * sin(0.92 + 0.53 * i)) * 0.27 + 0.5
            volume.addBall([x, y, z], strength: strength, subtract: 12)
        }
        volume.addPlane(.y, strength: 2, subtract: 12)
        let output = try volume.surface()
        let mesh = try #require(output)
        #expect(mesh.vertexCount == vertices)
        #expect(mesh.indices.count == triangles * 3)
        #expect(mesh.indices.prefix(6) == [0, 1, 2, 1, 3, 2])
        let first = mesh.vertex(at: 0)
        #expect(first.position == [-0.9166667, -0.70528215, -0.9583333])
        #expect(first.normal == [0, 1, 0])
        #expect(first.uv == [first.position.x, first.position.z])
    }
}

@Test func marchingCubesBoundaries() throws {
    #expect(throws: AssetError.invalidDimension) { try MarchingCubes(resolution: 3) }
    #expect(throws: AssetError.invalidDimension) { try MarchingCubes(resolution: Int.max) }
    var volume = try MarchingCubes(resolution: 18)
    volume.addBall([0.5, 0.5, 0.5], strength: 0, subtract: 12)
    volume.addBall([100, 0.5, 0.5], strength: 1, subtract: 12)
    #expect(try volume.surface() == nil)
    volume.addBall([0.5, 0.5, 0.5], strength: 1, subtract: 12)
    #expect(throws: AssetError.sizeOverflow) { try volume.surface(triangleLimit: 1) }
    let output = try volume.surface()
    let mesh = try #require(output)
    #expect(mesh.vertexCount > 0)
    for i in 0..<mesh.vertexCount {
        let v = mesh.vertex(at: i)
        #expect((v.position * v.normal).sum() > 0)
        #expect(abs((v.normal * v.normal).sum() - 1) < 0.00001)
    }
    volume.addBall([0.5, 0.5, 0.5], strength: -1, subtract: 12)
    #expect(try volume.surface() == nil)
    for axis in [MarchingCubes.Axis.x, .y, .z] {
        volume.reset()
        volume.addPlane(axis, strength: 2, subtract: 12)
        let plane = try volume.surface()
        #expect(plane?.indices.count == 15 * 15 * 6)
        #expect(plane?.vertex(at: 0).normal[axis.rawValue] == 1)
    }
}
