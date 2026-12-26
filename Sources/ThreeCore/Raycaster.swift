/// A half-line with an origin and a direction. The initializer normalizes the direction. Ray()
/// starts at the origin and points along the negative Z axis.
public struct Ray: Sendable {
    public var origin, direction: Vector3

    public init(origin: Vector3 = .zero, direction: Vector3 = [0, 0, -1]) {
        self.origin = origin
        self.direction = normalized(direction)
    }
}

/// A hit on one triangle. The point is in world coordinates, uv is interpolated across the
/// triangle and instanceId identifies the copy hit in an InstancedMesh.
@MainActor
public struct Intersection {
    public let object: Mesh
    public let instanceId: Int?
    public let faceIndex: Int
    public let distance: Float
    public let point: Vector3
    public let uv: SIMD2<Float>
}

/// Finds mesh intersections in order of increasing distance. Call setFromCamera([0, 0], camera:
/// camera) to aim through the center of the view, then use intersectObject(scene).first for the
/// nearest hit.
@MainActor
public final class Raycaster {
    public var ray: Ray
    public var layers = Layers()
    public var near, far: Float

    public init(origin: Vector3 = .zero, direction: Vector3 = [0, 0, -1],
                near: Float = 0, far: Float = .infinity) {
        self.ray = Ray(origin: origin, direction: direction)
        self.near = near
        self.far = far
    }

    /// Coordinates are normalized device coordinates with +Y pointing up.
    public func setFromCamera(_ point: SIMD2<Float>, camera: Camera) {
        camera.updateMatrixWorld()
        let m = camera.projectionMatrix
        let world = camera.matrixWorld
        if camera is PerspectiveCamera {
            let local = SIMD4((point.x + m.z.x) / m.x.x, (point.y + m.z.y) / m.y.y, -1, 0)
            ray = Ray(origin: world.w.xyz, direction: (world * local).xyz)
        } else {
            let local = SIMD4((point.x - m.w.x) / m.x.x, (point.y - m.w.y) / m.y.y, 0, 1)
            ray = Ray(origin: (world * local).xyz, direction: -world.z.xyz)
        }
    }

    public func intersectObject(_ object: Object3D, recursive: Bool = true) -> [Intersection] {
        object.updateMatrixWorld()
        var hits: [Intersection] = []
        func visit(_ node: Object3D) {
            let included = layers.test(node.layers)
            if included, let batch = node as? InstancedMesh {
                for index in 0..<batch.count {
                    intersect(batch, world: batch.matrixWorld * batch.getMatrixAt(index), instance: index, hits: &hits)
                }
            } else if included, let mesh = node as? Mesh {
                intersect(mesh, world: mesh.matrixWorld, instance: nil, hits: &hits)
            }
            if recursive { for child in node.children { visit(child) } }
        }
        visit(object)
        hits.sort { $0.distance < $1.distance }
        return hits
    }

    private func intersectsBounds(_ data: GeometryData, origin: Vector3, direction: Vector3) -> Bool {
        var entry = max(near, 0), exit = far
        for axis in 0..<3 {
            let low = data.minimum[axis] - origin[axis]
            let high = data.maximum[axis] - origin[axis]
            if direction[axis] == 0 {
                if low > 0 || high < 0 { return false }
            } else {
                let t0 = low / direction[axis], t1 = high / direction[axis]
                entry = max(entry, min(t0, t1))
                exit = min(exit, max(t0, t1))
                if entry > exit { return false }
            }
        }
        return true
    }

    private func intersect(_ mesh: Mesh, world: Matrix4, instance: Int?, hits: inout [Intersection]) {
        guard let inverse = world.invertedAffine() else { return }
        let origin = (inverse * SIMD4(ray.origin, 1)).xyz
        // Leave the direction unnormalized in object space. The triangle
        // parameter then measures world distance even with nonuniform scales.
        let direction = (inverse * SIMD4(ray.direction, 0)).xyz
        let data = mesh.geometry.data
        guard intersectsBounds(data, origin: origin, direction: direction) else { return }
        for start in stride(from: 0, to: data.indices.count, by: 3) {
            let i = Int(data.indices[start]), j = Int(data.indices[start + 1]), k = Int(data.indices[start + 2])
            let a = data.position(at: i)
            let ab = data.position(at: j) - a
            let ac = data.position(at: k) - a
            let p = cross(direction, ac)
            let det = dot(ab, p)
            guard det != 0 else { continue }
            if mesh.material.side == .front && det < 0 { continue }
            if mesh.material.side == .back && det > 0 { continue }
            let s = origin - a
            let u = dot(s, p) / det
            guard u >= 0, u <= 1 else { continue }
            let q = cross(s, ab)
            let v = dot(direction, q) / det
            guard v >= 0, u + v <= 1 else { continue }
            let t = dot(ac, q) / det
            guard t >= 0, t >= near, t <= far else { continue }
            func uv(_ index: Int) -> SIMD2<Float> {
                let base = index * (GeometryData.stride / 4) + 6
                return [data.packed[base], data.packed[base + 1]]
            }
            let interpolated = uv(i) * (1 - u - v) + uv(j) * u + uv(k) * v
            hits.append(Intersection(object: mesh, instanceId: instance, faceIndex: start / 3, distance: t,
                                     point: ray.origin + ray.direction * t, uv: interpolated))
        }
    }
}
