import Foundation

/// A regular icosahedron, optionally subdivided and projected onto a sphere.
/// Each original edge gets `detail + 1` segments. Detail zero has flat faces.
/// Shared positions keep their own corners for normals and the UV seam.
public final class IcosahedronGeometry: Geometry {
    public init(radius: Float = 1, detail: Int = 0) throws {
        guard radius.isFinite, radius > 0, detail >= 0 else { throw AssetError.invalidDimension }
        let limit = min(Int(clamping: UInt32.max), Int.max / MemoryLayout<Vertex>.stride)
        guard detail < limit, detail + 1 <= limit / 60 / (detail + 1) else { throw AssetError.sizeOverflow }
        let segments = detail + 1
        let count = 60 * segments * segments
        typealias Point = SIMD3<Double>
        let t = (1 + sqrt(5.0)) / 2
        let corners: [Point] = [
            [-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0],
            [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t],
            [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1],
        ]
        // Preserve three.js r188 face order for raycasting.
        let faces = [
            (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
            (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
            (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
            (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1),
        ]
        var vertices = [Vertex]()
        vertices.reserveCapacity(count)

        func row(_ a: Point, _ b: Point, _ c: Point, at i: Int) -> [Point] {
            let fraction = Double(i) / Double(segments)
            let left = a + (c - a) * fraction
            let right = b + (c - b) * fraction
            let remaining = segments - i
            return (0...remaining).map { j in
                let p = left + (right - left) * (Double(j) / Double(max(remaining, 1)))
                return p / sqrt((p * p).sum())
            }
        }

        func triangle(_ a: Point, _ b: Point, _ c: Point) {
            let center = a + b + c
            let azimuth = atan2(center.z, -center.x)
            func longitude(_ p: Point) -> Double {
                // A pole has no unique longitude. Use this face's center.
                let angle = p.x == 0 && p.z == 0 ? azimuth : atan2(p.z, -p.x)
                let u = angle / (2 * .pi) + 0.5
                return azimuth < 0 && u == 1 ? 0 : u
            }
            let u = SIMD3(longitude(a), longitude(b), longitude(c))
            let seam = u.max() > 0.9 && u.min() < 0.1
            let flat = normalized(cross(Vector3(b - a), Vector3(c - a)))
            func append(_ p: Point, _ x: Double) {
                let y = 0.5 + atan2(p.y, hypot(p.x, p.z)) / .pi
                let uv = SIMD2(Float(seam && x < 0.2 ? x + 1 : x), Float(y))
                vertices.append(Vertex(Vector3(p * Double(radius)), normal: detail == 0 ? flat : Vector3(p), uv: uv))
            }
            append(a, u.x)
            append(b, u.y)
            append(c, u.z)
        }

        for (ia, ib, ic) in faces {
            let a = corners[ia], b = corners[ib], c = corners[ic]
            var upper = row(a, b, c, at: 0)
            for i in 1...segments {
                let lower = row(a, b, c, at: i)
                for j in lower.indices {
                    triangle(upper[j + 1], lower[j], upper[j])
                    if j + 1 < lower.count { triangle(upper[j + 1], lower[j + 1], lower[j]) }
                }
                upper = lower
            }
        }
        try super.init(GeometryData(vertices: vertices, indices: Array(0..<UInt32(count))))
    }
}
