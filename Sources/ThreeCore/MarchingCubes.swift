/// A scalar field sampled on a cubic lattice. Centers and plane distances
/// use unit coordinates. The extracted mesh spans [-1, 1] on each axis.
///
/// Adapted from the three.js r188 MarchingCubes addon. See ThirdParty/Three.js-LICENSE.
public struct MarchingCubes: Sendable {
    public enum Axis: Int, Sendable { case x, y, z }

    public let resolution: Int
    private var field: [Float]

    /// Reserve one sample on each side for central differences. Bound the
    /// allocation to 256³ single-precision samples (64 MiB).
    public init(resolution: Int) throws {
        guard (4...256).contains(resolution) else { throw AssetError.invalidDimension }
        self.resolution = resolution
        field = Array(repeating: 0, count: resolution * resolution * resolution)
    }

    public mutating func reset() {
        field.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
    }

    /// Only update lattice points inside the support of the ball.
    /// Negative strength removes material with the same falloff.
    public mutating func addBall(_ center: SIMD3<Double>, strength: Double, subtract: Double) {
        let limit = abs(strength) / subtract - 0.000001
        guard strength.isFinite, subtract.isFinite, subtract > 0, limit > 0,
              center.x.isFinite, center.y.isFinite, center.z.isFinite else { return }
        let n = resolution, scale = Double(n), step = 1 / scale
        let radius = limit.squareRoot()
        func span(_ c: Double, _ r: Double) -> Range<Int> {
            let low = Int(max(1, min(scale - 1, ((c - r) * scale).rounded(.down))))
            let high = Int(max(1, min(scale - 1, ((c + r) * scale).rounded(.up))))
            return low..<high
        }
        let offset = strength < 0 ? -subtract : subtract
        let ys = span(center.y, radius)
        for z in span(center.z, radius) {
            let dz = Double(z) * step - center.z
            for y in ys {
                let dy = Double(y) * step - center.y
                let yz = dy * dy + dz * dz
                guard yz < limit else { continue }
                let row = (z * n + y) * n
                for x in span(center.x, (limit - yz).squareRoot()) {
                    let dx = Double(x) * step - center.x
                    let d = dx * dx + yz
                    if d < limit {
                        field[row + x] = Float(Double(field[row + x]) + strength / (0.000001 + d) - offset)
                    }
                }
            }
        }
    }

    /// Add a floor or wall on the low side of the selected axis.
    public mutating func addPlane(_ axis: Axis, strength: Double, subtract: Double) {
        guard strength.isFinite, subtract.isFinite, strength > 0, subtract > 0 else { return }
        let n = resolution, step = 1 / Double(n)
        let strides = [1, n, n * n]
        let dx = strides[axis.rawValue]
        let dy = axis == .x ? n : 1, dz = axis == .z ? n : n * n
        for i in 0..<n {
            let d = Double(i) * step
            let value = Float(strength / (0.0001 + d * d) - subtract)
            guard value > 0 else { break }
            for z in 0..<n {
                let row = i * dx + z * dz
                for y in 0..<n { field[row + y * dy] += value }
            }
        }
    }

    /// Interpolate the requested isosurface. The output reuses vertices
    /// along shared edges. An empty field produces no mesh.
    public func surface(isolation: Float = 80, triangleLimit: Int = 100_000) throws -> GeometryData? {
        guard isolation.isFinite, triangleLimit > 0, triangleLimit <= Int.max / 3 else {
            throw AssetError.invalidDimension
        }
        let n = resolution, plane = n * n
        let strides = [1, n, plane]
        let delta = 2 / Double(n)
        var vertices: [Vertex] = [], indices: [UInt32] = []
        // An edge is identified by its lower endpoint and axis. Keep only
        // the two adjacent z slices, irrespective of the field depth.
        var cache = [UInt32](repeating: .max, count: 6 * plane)
        var cell = [UInt32](repeating: 0, count: 12)
        let triangles = Self.triangles
        let masks = Self.masks

        func gradient(_ i: Int) -> SIMD3<Double> {
            let v = SIMD3(Double(field[i - 1]) - Double(field[i + 1]),
                          Double(field[i - n]) - Double(field[i + n]),
                          Double(field[i - plane]) - Double(field[i + plane]))
            // Match the Float32 slice cache of the addon.
            return SIMD3<Double>(Vector3(Self.unit(v)))
        }

        for z in 1..<(n - 2) {
            try Task.checkCancellation()
            let end = ((z + 1) % 2) * plane * 3
            cache.withUnsafeMutableBufferPointer {
                $0.baseAddress!.advanced(by: end).update(repeating: .max, count: plane * 3)
            }
            for y in 1..<(n - 2) {
                let row = z * plane + y * n
                for x in 1..<(n - 2) {
                    let a = row + x, b = a + n, c = a + plane, d = c + n
                    var cube = field[a] < isolation ? 1 : 0
                    if field[a + 1] < isolation { cube |= 2 }
                    if field[b + 1] < isolation { cube |= 4 }
                    if field[b] < isolation { cube |= 8 }
                    if field[c] < isolation { cube |= 16 }
                    if field[c + 1] < isolation { cube |= 32 }
                    if field[d + 1] < isolation { cube |= 64 }
                    if field[d] < isolation { cube |= 128 }
                    var edges = masks[cube]
                    guard edges != 0 else { continue }
                    while edges != 0 {
                        let edge = edges.trailingZeroBitCount
                        edges &= edges - 1
                        let offset = Self.edgeOffsets[edge]
                        let axis = offset.w
                        let i = a + offset.x + n * offset.y + plane * offset.z
                        let slot = 3 * (i % (2 * plane)) + axis
                        if cache[slot] == .max {
                            let j = i + strides[axis]
                            let u = (Double(isolation) - Double(field[i])) / (Double(field[j]) - Double(field[i]))
                            let corner = SIMD3(Double(x), Double(y), Double(z)) * delta - SIMD3(repeating: 1)
                            var position = corner + SIMD3(Double(offset.x), Double(offset.y), Double(offset.z)) * delta
                            position[axis] += u * delta
                            let start = gradient(i)
                            let normal = Self.unit(start + (gradient(j) - start) * u)
                            let p = Vector3(position)
                            cache[slot] = UInt32(vertices.count)
                            vertices.append(Vertex(p, normal: Vector3(normal), uv: [p.x, p.z]))
                        }
                        cell[edge] = cache[slot]
                    }
                    var at = cube * 16
                    while triangles[at] != 15 {
                        guard indices.count < triangleLimit * 3 else { throw AssetError.sizeOverflow }
                        indices.append(cell[Int(triangles[at])])
                        at += 1
                    }
                }
            }
        }
        return indices.isEmpty ? nil : try GeometryData(vertices: vertices, indices: indices)
    }

    private static func unit(_ v: SIMD3<Double>) -> SIMD3<Double> {
        let length = (v * v).sum().squareRoot()
        return length > 0 ? v / length : .zero
    }

    // Lower corner x, y, z and direction of each of the twelve edges.
    private static let edgeOffsets: [SIMD4<Int>] = [
        [0,0,0,0], [1,0,0,1], [0,1,0,0], [0,0,0,1],
        [0,0,1,0], [1,0,1,1], [0,1,1,0], [0,0,1,1],
        [0,0,0,2], [1,0,0,2], [1,1,0,2], [0,1,0,2]
    ]

    private static let masks: [UInt16] = (0..<256).map { cube in
        var mask: UInt16 = 0
        for edge in triangles[cube * 16..<(cube + 1) * 16] where edge != 15 { mask |= 1 << edge }
        return mask
    }

    // Cory Gene Bloyd's triangle table, via Paul Bourke and three.js r188.
    // Each case has 16 hexadecimal edge IDs. F terminates the triangle list.
    private static let triangles: [UInt8] = """
    FFFFFFFFFFFFFFFF 083FFFFFFFFFFFFF 019FFFFFFFFFFFFF 183981FFFFFFFFFF
    12AFFFFFFFFFFFFF 08312AFFFFFFFFFF 92A029FFFFFFFFFF 2832A8A98FFFFFFF
    3B2FFFFFFFFFFFFF 0B28B0FFFFFFFFFF 19023BFFFFFFFFFF 1B219B98BFFFFFFF
    3A1BA3FFFFFFFFFF 0A108A8BAFFFFFFF 3903B9BA9FFFFFFF 98AA8BFFFFFFFFFF
    478FFFFFFFFFFFFF 430734FFFFFFFFFF 019847FFFFFFFFFF 419471731FFFFFFF
    12A847FFFFFFFFFF 34730412AFFFFFFF 92A902847FFFFFFF 2A9297273794FFFF
    8473B2FFFFFFFFFF B47B24204FFFFFFF 90184723BFFFFFFF 47B94B9B2921FFFF
    3A13BA784FFFFFFF 1BA14B1047B4FFFF 47890B9BAB03FFFF 47B4B99BAFFFFFFF
    954FFFFFFFFFFFFF 954083FFFFFFFFFF 054150FFFFFFFFFF 854835315FFFFFFF
    12A954FFFFFFFFFF 30812A495FFFFFFF 52A542402FFFFFFF 2A5325354348FFFF
    95423BFFFFFFFFFF 0B208B495FFFFFFF 05401523BFFFFFFF 21525828B485FFFF
    A3BA13954FFFFFFF 4950818A18BAFFFF 54050B5BAB03FFFF 54858AA8BFFFFFFF
    978579FFFFFFFFFF 930953573FFFFFFF 078017157FFFFFFF 153357FFFFFFFFFF
    978957A12FFFFFFF A12950530573FFFF 802825857A52FFFF 2A5253357FFFFFFF
    7957893B2FFFFFFF 95797292027BFFFF 23B018178157FFFF B21B17715FFFFFFF
    958857A13A3BFFFF 5705097B010ABA0F BA0B03A50807570F BA57B5FFFFFFFFFF
    A65FFFFFFFFFFFFF 0835A6FFFFFFFFFF 9015A6FFFFFFFFFF 1831985A6FFFFFFF
    165261FFFFFFFFFF 165126308FFFFFFF 965906026FFFFFFF 598582526328FFFF
    23BA65FFFFFFFFFF B08B20A65FFFFFFF 01923B5A6FFFFFFF 5A61929B298BFFFF
    63B653513FFFFFFF 08B0B50515B6FFFF 3B6036065059FFFF 65969BB98FFFFFFF
    5A6478FFFFFFFFFF 43047365AFFFFFFF 1905A6847FFFFFFF A65197173794FFFF
    612651478FFFFFFF 125526304347FFFF 847905065026FFFF 739794329596269F
    3B2784A65FFFFFFF 5A647242027BFFFF 01947823B5A6FFFF 9219B294B7B45A6F
    8473B53515B6FFFF 51B5B610B7B404BF 059065036B63847F 65969B4797B9FFFF
    A4964AFFFFFFFFFF 4A649A083FFFFFFF A01A60640FFFFFFF 83181686461AFFFF
    149124264FFFFFFF 308129249264FFFF 024426FFFFFFFFFF 832824426FFFFFFF
    A49A64B23FFFFFFF 08228B49A4A6FFFF 3B201606461AFFFF 64161A48121B8B1F
    964936913B63FFFF 8B1810B61914641F 3B6360064FFFFFFF 648B68FFFFFFFFFF
    7A678A89AFFFFFFF 0730A709A67AFFFF A671A7178180FFFF A67A71173FFFFFFF
    126168189867FFFF 269291679093739F 780706602FFFFFFF 732672FFFFFFFFFF
    23BA68A89867FFFF 20727B09767A9A7F 1801781A767A23BF B21B17A61671FFFF
    896867916B63136F 091B67FFFFFFFFFF 7807063B0B60FFFF 7B6FFFFFFFFFFFFF
    76BFFFFFFFFFFFFF 308B76FFFFFFFFFF 019B76FFFFFFFFFF 819831B76FFFFFFF
    A126B7FFFFFFFFFF 12A3086B7FFFFFFF 2902A96B7FFFFFFF 6B72A3A83A98FFFF
    723627FFFFFFFFFF 708760620FFFFFFF 276237019FFFFFFF 162186198876FFFF
    A76A17137FFFFFFF A7617A187108FFFF 03707A0A96A7FFFF 76A7A88A9FFFFFFF
    684B86FFFFFFFFFF 36B306046FFFFFFF 86B846901FFFFFFF 946963931B36FFFF
    6846B82A1FFFFFFF 12A30B06B046FFFF 4B846B0292A9FFFF A93A32943B36463F
    823842462FFFFFFF 042462FFFFFFFFFF 190234246438FFFF 194142246FFFFFFF
    8138618466A1FFFF A10A06604FFFFFFF 4634386A3039A93F A946A4FFFFFFFFFF
    49576BFFFFFFFFFF 083495B76FFFFFFF 50154076BFFFFFFF B76834354315FFFF
    954A1276BFFFFFFF 6B712A083495FFFF 76B54A42A402FFFF 348354325A52B76F
    723762549FFFFFFF 954086062687FFFF 362376150540FFFF 628687218485158F
    954A16176137FFFF 16A176107870954F 40A4A503A6A737AF 76A7A854A48AFFFF
    6956B9B89FFFFFFF 36B063056095FFFF 0B805B01556BFFFF 6B3635531FFFFFFF
    12A95B9B8B56FFFF 0B306B09656912AF B85B56805A52025F 6B36352A3A53FFFF
    589528562382FFFF 956960062FFFFFFF 158180568382628F 156216FFFFFFFFFF
    13616A386569896F A10A06950560FFFF 03856AFFFFFFFFFF A56FFFFFFFFFFFFF
    B5A75BFFFFFFFFFF B5AB75830FFFFFFF 5B75AB190FFFFFFF A75AB7981831FFFF
    B12B71751FFFFFFF 08312717572BFFFF 9759279022B7FFFF 75272B592328982F
    25A235375FFFFFFF 820852875A25FFFF 9015A35373A2FFFF 982921872A25752F
    135375FFFFFFFFFF 087071175FFFFFFF 903935537FFFFFFF 987597FFFFFFFFFF
    5845A8AB8FFFFFFF 5045B05ABB30FFFF 01984A8ABA45FFFF AB4A45B34941314F
    2512852B8458FFFF 04B0B345B2B151BF 0250592B5458B85F 9452B3FFFFFFFFFF
    25A352345384FFFF 5A2524420FFFFFFF 3A235A385458019F 5A2524192942FFFF
    845853351FFFFFFF 045105FFFFFFFFFF 845853905035FFFF 945FFFFFFFFFFFFF
    4B749B9ABFFFFFFF 0834979B79ABFFFF 1AB1B414074BFFFF 3143481A474BAB4F
    4B79B492B912FFFF 9749B791B2B1083F B74B42240FFFFFFF B74B42834324FFFF
    29A279237749FFFF 9A7974A27870207F 37A3A274A1A040AF 1A2874FFFFFFFFFF
    491417713FFFFFFF 491417081871FFFF 403743FFFFFFFFFF 487FFFFFFFFFFFFF
    9A8AB8FFFFFFFFFF 30939BB9AFFFFFFF 01A0A88ABFFFFFFF 31AB3AFFFFFFFFFF
    12B1B99B8FFFFFFF 30939B1292B9FFFF 02B80BFFFFFFFFFF 32BFFFFFFFFFFFFF
    23828AA89FFFFFFF 9A2092FFFFFFFFFF 23828A0181A8FFFF 1A2FFFFFFFFFFFFF
    138918FFFFFFFFFF 091FFFFFFFFFFFFF 038FFFFFFFFFFFFF FFFFFFFFFFFFFFFF
    """.utf8.compactMap {
        switch $0 {
        case 48...57: $0 - 48
        case 65...70: $0 - 55
        default: nil
        }
    }
}
