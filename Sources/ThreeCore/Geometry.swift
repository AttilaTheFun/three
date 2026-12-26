/// A failure to construct geometry or a texture. Check the dimensions, attribute lengths and
/// triangle indices supplied to the initializer.
public enum AssetError: Error, Equatable {
    case invalidDimension, invalidAttribute(String), invalidIndex(UInt32), incompleteTriangles, sizeOverflow
}

/// One point on a mesh with a normal and two sets of texture coordinates. The second set
/// defaults to the first when you omit uv1.
public struct Vertex: Equatable, Sendable {
    public var position: Vector3
    public var normal: Vector3
    public var uv: SIMD2<Float>
    public var uv1: SIMD2<Float>

    public init(_ position: Vector3, normal: Vector3 = [0, 0, 1],
                uv: SIMD2<Float> = .zero, uv1: SIMD2<Float>? = nil) {
        self.position = position
        self.normal = normal
        self.uv = uv
        self.uv1 = uv1 ?? uv
    }

    /// Preserve shared vertices on coplanar faces. Split a corner when it
    /// needs a different flat normal, retaining both texture coordinates.
    static func setIndexedFaceNormals(_ vertices: inout [Vertex], indices: inout [UInt32]) throws {
        var assigned = [Bool](repeating: false, count: vertices.count)
        for i in stride(from: 0, to: indices.count - 2, by: 3) {
            if i.isMultiple(of: 4096) { try Task.checkCancellation() }
            let a = vertices[Int(indices[i])].position
            let b = vertices[Int(indices[i + 1])].position
            let c = vertices[Int(indices[i + 2])].position
            let normal = normalized(cross(b - a, c - a))
            if normal == .zero { continue }
            for j in i...i + 2 {
                let index = Int(indices[j])
                if !assigned[index] {
                    assigned[index] = true
                    vertices[index].normal = normal
                } else if vertices[index].normal != normal {
                    var vertex = vertices[index]
                    vertex.normal = normal
                    indices[j] = UInt32(vertices.count)
                    vertices.append(vertex)
                }
            }
        }
    }

    /// A non-indexed list has three distinct vertices per triangle. Compute
    /// each face from its current positions, retaining finite fallback values
    /// if a pose happens to collapse a triangle.
    static func setFaceNormals(_ vertices: inout [Vertex]) throws {
        for i in stride(from: 0, to: vertices.count - 2, by: 3) {
            if i.isMultiple(of: 4096) { try Task.checkCancellation() }
            let a = vertices[i].position
            let normal = normalized(cross(vertices[i + 1].position - a, vertices[i + 2].position - a))
            if normal == .zero { continue }
            for j in i...i + 2 { vertices[j].normal = normal }
        }
    }
}

/// Vertex attributes and triangle indices packed for rendering. Each group of three indices
/// describes one face. The initializer checks the indices and computes the local bounds.
public struct GeometryData: Sendable {
    public struct Attribute: Equatable, Sendable {
        public enum Semantic: Sendable { case position, normal, uv, uv1 }
        public enum Format: Sendable { case float2, float3 }
        public let semantic: Semantic
        public let format: Format
        public let offset: Int
    }
    public static let stride = 40
    public static let attributes: [Attribute] = [
        .init(semantic: .position, format: .float3, offset: 0),
        .init(semantic: .normal, format: .float3, offset: 12),
        .init(semantic: .uv, format: .float2, offset: 24),
        .init(semantic: .uv1, format: .float2, offset: 32),
    ]

    public let packed: [Float]
    public let indices: [UInt32]
    public let minimum, maximum: Vector3
    public var vertexCount: Int { packed.count / 10 }

    public init(vertices: [Vertex], indices: [UInt32]) throws {
        guard !indices.isEmpty, indices.count.isMultiple(of: 3) else { throw AssetError.incompleteTriangles }
        guard vertices.count <= Int.max / Self.stride, indices.count <= Int.max / 4 else {
            throw AssetError.sizeOverflow
        }
        for index in indices where UInt64(index) >= UInt64(vertices.count) {
            throw AssetError.invalidIndex(index)
        }
        var bytes: [Float] = []
        bytes.reserveCapacity(vertices.count * 10)
        var low = Vector3(repeating: .infinity), high = -low
        for v in vertices {
            for i in 0..<3 {
                low[i] = min(low[i], v.position[i])
                high[i] = max(high[i], v.position[i])
            }
            // SIMD3<Float> has a fourth padding lane in memory. Never upload it.
            bytes += [v.position.x, v.position.y, v.position.z, v.normal.x, v.normal.y, v.normal.z,
                      v.uv.x, v.uv.y, v.uv1.x, v.uv1.y]
        }
        guard bytes.allSatisfy(\.isFinite) else { throw AssetError.invalidAttribute("Non-finite vertex") }
        minimum = low
        maximum = high
        packed = bytes
        self.indices = indices
    }

    public func vertex(at index: Int) -> Vertex {
        let i = index * 10
        return Vertex(position(at: index), normal: [packed[i+3], packed[i+4], packed[i+5]],
                      uv: [packed[i+6], packed[i+7]], uv1: [packed[i+8], packed[i+9]])
    }

    public func position(at index: Int) -> Vector3 {
        let start = index * 10
        return [packed[start], packed[start + 1], packed[start + 2]]
    }
}

@MainActor
public class Asset {
    private static var nextID: UInt64 = 0
    public let id: UInt64
    public private(set) var version: UInt64 = 0
    init() { id = Asset.nextID; Asset.nextID &+= 1 }
    func changed() { version &+= 1 }
}

/// A mesh’s shape. Meshes can share a geometry. Replace its data to update all of them, or clone
/// it before editing one independently.
@MainActor
public class Geometry: Asset {
    public var data: GeometryData { didSet { changed() } }
    public init(_ data: GeometryData) { self.data = data }
    public func clone() -> Geometry { Geometry(data) }
}

/// The builder converts any typed CPU record to the renderer's explicit byte layout.
public final class BufferGeometry<Record>: Geometry {
    public init(vertices: [Record], indices: [UInt32], attributes: (Record) throws -> Vertex) throws {
        try super.init(GeometryData(vertices: vertices.map(attributes), indices: indices))
    }
}

/// A box centered at the origin with separate normals and texture coordinates on each face.
/// BoxGeometry() makes a cube one unit wide.
public final class BoxGeometry: Geometry {
    public init(_ width: Float = 1, _ height: Float = 1, _ depth: Float = 1) {
        let half = Vector3(width, height, depth) * 0.5
        precondition(width.isFinite && height.isFinite && depth.isFinite)
        var vertices: [Vertex] = [], indices: [UInt32] = []
        // Face order, U and V axes follow Three.js BoxGeometry at the reference pin.
        func face(_ u: Int, _ v: Int, _ w: Int, _ du: Float, _ dv: Float, _ sign: Float) {
            let base = UInt32(vertices.count)
            for row in 0...1 {
                for col in 0...1 {
                    var p = Vector3.zero, n = Vector3.zero
                    p[u] = (col == 0 ? -du : du) * half[u]
                    p[v] = (row == 0 ? -dv : dv) * half[v]
                    p[w] = sign * half[w]
                    n[w] = sign
                    vertices.append(Vertex(p, normal: n, uv: [Float(col), 1 - Float(row)]))
                }
            }
            indices += [base, base + 2, base + 1, base + 2, base + 3, base + 1]
        }
        face(2, 1, 0, -1, -1, 1)
        face(2, 1, 0, 1, -1, -1)
        face(0, 2, 1, 1, 1, 1)
        face(0, 2, 1, 1, -1, -1)
        face(0, 1, 2, 1, -1, 1)
        face(0, 1, 2, -1, -1, -1)
        // All 36 indices address the 24 finite vertices constructed above.
        super.init(try! GeometryData(vertices: vertices, indices: indices))
    }
}
