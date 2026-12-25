import Foundation

public typealias Vector3 = SIMD3<Float>

public func dot(_ a: Vector3, _ b: Vector3) -> Float {
    let p = a * b
    return p.x + p.y + p.z
}

public func cross(_ a: Vector3, _ b: Vector3) -> Vector3 {
    [a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x]
}

public func normalized(_ v: Vector3) -> Vector3 {
    let length = dot(v, v).squareRoot()
    return length == 0 ? .zero : v / length
}

public struct Euler: Sendable, Equatable {
    public enum Order: String, CaseIterable, Sendable {
        case xyz, yzx, zxy, xzy, yxz, zyx

        // Axis permutation and its handedness.
        var axes: (Int, Int, Int, Float) {
            switch self {
            case .xyz: (0, 1, 2, 1)
            case .yzx: (1, 2, 0, 1)
            case .zxy: (2, 0, 1, 1)
            case .xzy: (0, 2, 1, -1)
            case .yxz: (1, 0, 2, -1)
            case .zyx: (2, 1, 0, -1)
            }
        }
    }

    public var x, y, z: Float
    public var order: Order

    public init(_ x: Float = 0, _ y: Float = 0, _ z: Float = 0, order: Order = .xyz) {
        self.x = x
        self.y = y
        self.z = z
        self.order = order
    }

    public init(_ quaternion: Quaternion, order: Order = .xyz) {
        let m = quaternion.matrix
        let (i, j, k, sign) = order.axes
        let sine = sign * m[row: i, column: k]
        var angles = Vector3.zero
        angles[j] = asin(max(-1, min(1, sine)))
        if abs(sine) < 0.9999999 {
            angles[i] = atan2(-sign * m[row: j, column: k], m[row: k, column: k])
            angles[k] = atan2(-sign * m[row: i, column: j], m[row: i, column: i])
        } else {
            angles[i] = atan2(sign * m[row: k, column: j], m[row: j, column: j])
        }
        self.init(angles.x, angles.y, angles.z, order: order)
    }
}

public struct Quaternion: Sendable, Equatable {
    public var x, y, z, w: Float

    public init(_ x: Float = 0, _ y: Float = 0, _ z: Float = 0, _ w: Float = 1) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public init(_ euler: Euler) {
        let half = Vector3(euler.x, euler.y, euler.z) * 0.5
        func rotation(_ axis: Int) -> Self {
            var v = Vector3.zero
            v[axis] = sin(half[axis])
            return Self(v.x, v.y, v.z, cos(half[axis]))
        }
        let (i, j, k, _) = euler.order.axes
        self = rotation(i) * rotation(j) * rotation(k)
    }

    public static func * (a: Self, b: Self) -> Self {
        let u = Vector3(a.x, a.y, a.z), v = Vector3(b.x, b.y, b.z)
        let p = u * b.w + v * a.w + cross(u, v)
        return Self(p.x, p.y, p.z, a.w * b.w - dot(u, v))
    }

    public func normalized() -> Self {
        let v = SIMD4(x, y, z, w)
        let length = (v * v).sum().squareRoot()
        guard length > 0 else { return Self() }
        let n = v / length
        return Self(n.x, n.y, n.z, n.w)
    }

    public func slerp(to end: Self, t: Float) -> Self {
        let a = SIMD4(x, y, z, w)
        var b = SIMD4(end.x, end.y, end.z, end.w)
        var cosine = (a * b).sum()
        if cosine < 0 { b = -b; cosine = -cosine }
        let value: SIMD4<Float>
        if cosine > 0.9995 {
            value = a + (b - a) * t
        } else {
            let angle = acos(cosine)
            value = (a * sin((1 - t) * angle) + b * sin(t * angle)) / sin(angle)
        }
        return Self(value.x, value.y, value.z, value.w).normalized()
    }

    public var matrix: Matrix4 {
        let xx = x*x, yy = y*y, zz = z*z
        let xy = x*y, xz = x*z, yz = y*z, wx = w*x, wy = w*y, wz = w*z
        return Matrix4([1 - 2*(yy + zz), 2*(xy + wz), 2*(xz - wy), 0],
                       [2*(xy - wz), 1 - 2*(xx + zz), 2*(yz + wx), 0],
                       [2*(xz + wy), 2*(yz - wx), 1 - 2*(xx + yy), 0])
    }
}
