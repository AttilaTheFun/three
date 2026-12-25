/// Column-major matrices. Camera space looks down −Z, clip depth is 0...1.
public struct Matrix4: Equatable, Sendable {
    public var x, y, z, w: SIMD4<Float>

    public init(_ x: SIMD4<Float> = [1, 0, 0, 0], _ y: SIMD4<Float> = [0, 1, 0, 0],
                _ z: SIMD4<Float> = [0, 0, 1, 0], _ w: SIMD4<Float> = [0, 0, 0, 1]) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public static func * (m: Self, v: SIMD4<Float>) -> SIMD4<Float> {
        let xy = m.x * v.x + m.y * v.y
        let zw = m.z * v.z + m.w * v.w
        return xy + zw
    }

    public static func * (a: Self, b: Self) -> Self {
        Self(a * b.x, a * b.y, a * b.z, a * b.w)
    }

    public static func perspective(left: Float, right: Float, bottom: Float, top: Float,
                                   near: Float, far: Float) -> Self {
        let dx = right - left, dy = top - bottom, depth = far / (near - far)
        return Self([2 * near / dx, 0, 0, 0], [0, 2 * near / dy, 0, 0],
                    [(right + left) / dx, (top + bottom) / dy, depth, -1], [0, 0, near * depth, 0])
    }

    public static func orthographic(left: Float, right: Float, bottom: Float, top: Float,
                                    near: Float, far: Float) -> Self {
        let dx = right - left, dy = top - bottom, depth = 1 / (near - far)
        return Self([2 / dx, 0, 0, 0], [0, 2 / dy, 0, 0], [0, 0, depth, 0],
                    [-(right + left) / dx, -(top + bottom) / dy, near * depth, 1])
    }
}

extension Matrix4 {
    subscript(row row: Int, column column: Int) -> Float {
        switch column {
        case 0: x[row]
        case 1: y[row]
        case 2: z[row]
        default: w[row]
        }
    }

    public init(position: Vector3, quaternion: Quaternion, scale: Vector3) {
        self = quaternion.matrix
        x *= scale.x
        y *= scale.y
        z *= scale.z
        w = SIMD4(position, 1)
    }

    public var determinant3: Float { dot(x.xyz, cross(y.xyz, z.xyz)) }

    public func invertedAffine() -> Self? {
        let det = determinant3
        guard det.isFinite, det != 0 else { return nil }
        let a = cross(y.xyz, z.xyz) / det
        let b = cross(z.xyz, x.xyz) / det
        let c = cross(x.xyz, y.xyz) / det
        return Self([a.x, b.x, c.x, 0], [a.y, b.y, c.y, 0], [a.z, b.z, c.z, 0],
                    [-dot(a, w.xyz), -dot(b, w.xyz), -dot(c, w.xyz), 1])
    }
}

extension SIMD4 where Scalar == Float {
    public var xyz: SIMD3<Float> { [x, y, z] }
}
