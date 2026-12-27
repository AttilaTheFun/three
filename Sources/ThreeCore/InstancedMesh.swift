/// One indexed draw. Each instance occupies four transform columns and
/// one linear color. A snapshot shares the backing array until the next edit.
public final class InstancedMesh: Mesh {
    /// Number of active instances, in 0...capacity. Decreasing this value
    /// leaves inactive records available for editing and later reactivation.
    public var count: Int {
        willSet { precondition((0...capacity).contains(newValue), "Invalid active instance count") }
        didSet { if count != oldValue { bounds = nil } }
    }
    public var capacity: Int { records.count / 5 }
    public private(set) var records: [SIMD4<Float>]
    private var bounds: (Vector3, Vector3)?
    private var geometryKey: AssetKey?

    public init(geometry: Geometry, material: Material, count: Int) throws {
        guard count >= 0, count <= Int.max / 80 else { throw AssetError.invalidDimension }
        self.count = count
        var records = [SIMD4<Float>]()
        records.reserveCapacity(count * 5)
        let unit = Matrix4()
        for _ in 0..<count {
            records += [unit.x, unit.y, unit.z, unit.w, SIMD4(repeating: 1)]
        }
        self.records = records
        super.init(geometry: geometry, material: material)
    }

    public func getMatrixAt(_ index: Int) -> Matrix4 {
        precondition((0..<capacity).contains(index))
        let i = index * 5
        return Matrix4(records[i], records[i+1], records[i+2], records[i+3])
    }

    /// Replaces the transform for one instance. The index must be in 0..<capacity.
    /// The transform must preserve orientation, so reflections and zero scale throw.
    public func setMatrixAt(_ index: Int, _ matrix: Matrix4) throws {
        guard (0..<capacity).contains(index) else { throw AssetError.invalidAttribute("Instance index") }
        guard matrix.determinant3 > 0 else { throw AssetError.invalidAttribute("Instance orientation") }
        let i = index * 5
        records[i] = matrix.x
        records[i+1] = matrix.y
        records[i+2] = matrix.z
        records[i+3] = matrix.w
        bounds = nil
    }

    /// Sets the linear RGB multiplier for the instance at the given zero-based index.
    public func setColorAt(_ index: Int, _ color: Vector3) throws {
        guard (0..<capacity).contains(index) else { throw AssetError.invalidAttribute("Instance index") }
        records[index * 5 + 4] = SIMD4(color, 1)
    }

    public func getColorAt(_ index: Int) -> Vector3 {
        precondition((0..<capacity).contains(index))
        return records[index * 5 + 4].xyz
    }

    func localBounds() -> (Vector3, Vector3) {
        guard count > 0 else { return (.zero, .zero) }
        let key = AssetKey(geometry)
        if let bounds, geometryKey == key { return bounds }
        let data = geometry.data
        let center = (data.maximum + data.minimum) * 0.5
        let extent = (data.maximum - data.minimum) * 0.5
        var low = Vector3(repeating: .infinity), high = -low
        for i in 0..<count {
            let m = getMatrixAt(i)
            let point = (m * SIMD4(center, 1)).xyz
            let radius = m.x.xyz.magnitudePerLane * extent.x
                + m.y.xyz.magnitudePerLane * extent.y + m.z.xyz.magnitudePerLane * extent.z
            low.replace(with: point - radius, where: point - radius .< low)
            high.replace(with: point + radius, where: point + radius .> high)
        }
        bounds = (low, high)
        geometryKey = key
        return (low, high)
    }
}

private extension SIMD3 where Scalar == Float {
    var magnitudePerLane: Self { [abs(x), abs(y), abs(z)] }
}
