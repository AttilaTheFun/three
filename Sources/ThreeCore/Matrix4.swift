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
