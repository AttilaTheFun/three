import Foundation

/// A tube swept along a torus knot. The winding numbers p and q control the
/// number of turns around the torus and through its hole. Both UV seams have
/// separate endpoint vertices, matching three.js TorusKnotGeometry (r188).
public final class TorusKnotGeometry: Geometry {
    public init(radius: Float = 1, tube: Float = 0.4, tubularSegments: Int = 64,
                radialSegments: Int = 8, p: Int = 2, q: Int = 3) throws {
        guard radius.isFinite, radius > 0, tube.isFinite, tube > 0,
              Double(radius) * 1.5 + Double(tube) <= Double(Float.greatestFiniteMagnitude),
              tubularSegments >= 3, radialSegments >= 3, p != 0 else {
            throw AssetError.invalidDimension
        }
        let limit = min(Int(clamping: UInt32.max), Int.max / MemoryLayout<Vertex>.stride)
        guard radialSegments < limit, tubularSegments < limit / (radialSegments + 1) else {
            throw AssetError.sizeOverflow
        }

        // Form the frame in double precision. The tangent is a difference
        // of two close samples, especially near the duplicated seam.
        typealias Point = SIMD3<Double>
        func point(_ angle: Double) -> Point {
            let phase = Double(q) / Double(p) * angle
            let r = Double(radius) * (2 + cos(phase)) * 0.5
            return [r * cos(angle), r * sin(angle), Double(radius) * sin(phase) * 0.5]
        }
        func crossProduct(_ a: Point, _ b: Point) -> Point {
            [a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x]
        }
        func unit(_ v: Point) throws -> Point {
            let length = (v * v).sum().squareRoot()
            guard length > 0 else { throw AssetError.invalidDimension }
            return v / length
        }
        var vertices = [Vertex]()
        var indices = [UInt32]()
        let columns = radialSegments + 1
        vertices.reserveCapacity((tubularSegments + 1) * columns)
        indices.reserveCapacity(tubularSegments * radialSegments * 6)
        for i in 0...tubularSegments {
            let u = Double(i) / Double(tubularSegments)
            let angle = u * Double(p) * .pi * 2
            let center = point(angle), next = point(angle + 0.01)
            let tangent = next - center
            let perpendicular = crossProduct(tangent, center + next)
            let across = try unit(crossProduct(perpendicular, tangent))
            let up = try unit(perpendicular)
            for j in 0...radialSegments {
                let v = Double(j) / Double(radialSegments)
                let normal = up * sin(v * .pi * 2) - across * cos(v * .pi * 2)
                let position = center + normal * Double(tube)
                vertices.append(Vertex(Vector3(position), normal: Vector3(normal), uv: [Float(u), Float(v)]))
                if i > 0 && j > 0 {
                    let a = UInt32((i - 1) * columns + j - 1)
                    let b = a + UInt32(columns)
                    indices += [a, b, a + 1, b, b + 1, a + 1]
                }
            }
        }
        try super.init(GeometryData(vertices: vertices, indices: indices))
    }
}
