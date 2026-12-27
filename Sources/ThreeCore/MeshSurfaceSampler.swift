/// Samples a snapshot of an indexed triangle surface in local coordinates.
/// Rebuild after changing the geometry. Construction is linear in the number
/// of faces. Sampling uses a binary search and three uniform random values.
public struct MeshSurfaceSampler: Sendable {
    public struct Sample: Sendable {
        public let faceIndex: Int
        public let position, normal: Vector3
        public let uv: SIMD2<Float>
    }

    private let data: GeometryData
    private let distribution: [Float]

    /// Multiply each triangle's area by the sum of the chosen attribute's
    /// first component at its corners, as in three.js. Nil uses area alone.
    @MainActor public init(_ mesh: Mesh, weightAttribute: GeometryData.Attribute.Semantic? = nil) throws {
        let data = mesh.geometry.data
        let weights: [Float]? = weightAttribute.map { attribute in
            let component: Int
            switch attribute {
            case .position: component = 0
            case .normal: component = 3
            case .uv: component = 6
            case .uv1: component = 8
            }
            return (0..<data.vertexCount).map { data.packed[$0 * 10 + component] }
        }
        try self.init(data, weights: weights)
    }

    /// Optional per-vertex weights must be nonnegative and finite. Zero-area
    /// and zero-weight triangles are never selected.
    public init(_ data: GeometryData, weights: [Float]? = nil) throws {
        if let weights {
            guard weights.count == data.vertexCount, weights.allSatisfy({ $0 >= 0 && $0.isFinite }) else {
                throw AssetError.invalidAttribute("Surface weights")
            }
        }
        self.data = data
        var distribution = [Float]()
        distribution.reserveCapacity(data.indices.count / 3)
        var total: Double = 0
        for i in stride(from: 0, to: data.indices.count, by: 3) {
            let a = Int(data.indices[i]), b = Int(data.indices[i + 1]), c = Int(data.indices[i + 2])
            let origin = SIMD3<Double>(data.position(at: a))
            let p = SIMD3<Double>(data.position(at: b)) - origin
            let q = SIMD3<Double>(data.position(at: c)) - origin
            let x = p.y * q.z - p.z * q.y
            let y = p.z * q.x - p.x * q.z
            let z = p.x * q.y - p.y * q.x
            let area = (x * x + y * y + z * z).squareRoot() * 0.5
            let weight = weights.map { Double($0[a]) + Double($0[b]) + Double($0[c]) } ?? 1
            // Match the two Float32 arrays used by MeshSurfaceSampler r188.
            total += Double(Float(area * weight))
            distribution.append(Float(total))
        }
        guard let last = distribution.last, last > 0, last.isFinite else {
            throw AssetError.invalidAttribute("Surface has no finite positive area")
        }
        self.distribution = distribution
    }

    /// Supply a generator returning values in [0, 1) to reproduce a sequence.
    public func sample(using random: () -> Double = { Double.random(in: 0..<1) }) -> Sample {
        let choice = random()
        var u = random(), v = random()
        precondition((0..<1).contains(choice) && (0..<1).contains(u) && (0..<1).contains(v))
        let threshold = choice * Double(distribution[distribution.count - 1])
        var low = 0, high = distribution.count - 1
        while low < high {
            let middle = low + (high - low) / 2
            if Double(distribution[middle]) <= threshold { low = middle + 1 }
            else { high = middle }
        }
        if u + v > 1 { u = 1 - u; v = 1 - v }
        let a = data.vertex(at: Int(data.indices[3 * low]))
        let b = data.vertex(at: Int(data.indices[3 * low + 1]))
        let c = data.vertex(at: Int(data.indices[3 * low + 2]))
        let x = Float(u), y = Float(v), z = Float(1 - (u + v))
        let position = a.position * x + b.position * y + c.position * z
        let normal = normalized(a.normal * x + b.normal * y + c.normal * z)
        let uv = a.uv * x + b.uv * y + c.uv * z
        return Sample(faceIndex: low, position: position, normal: normal, uv: uv)
    }
}
