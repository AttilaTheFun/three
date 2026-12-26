import Foundation
import Three

/// Three.js r188 webgl_geometry_terrain_raycast and ImprovedNoise.js.
/// See ThirdParty/Three.js-LICENSE. Fix the noise slice for repeatable picking.
@MainActor
final class TerrainDemo {
    let scene = Scene()
    let camera = PerspectiveCamera(fov: 60, near: 10, far: 20000)
    let terrain: Mesh
    let marker: Mesh
    private let focus: Vector3
    private let raycaster = Raycaster()
    private var azimuth: Float = 0
    private var elevation: Float = .pi / 4
    private var radius: Float = 2000 * Float(2).squareRoot()
    private var drag = SIMD2<Float>.zero
    private var pinch: Float = 1

    init() throws {
        let heights = HeightField.generate()
        focus = [0, 500 + Float(heights[128 * 256 + 128]), 0]
        terrain = try HeightField.mesh(heights)
        marker = try Self.cone()
        scene.add(terrain)
        scene.add(marker)
        placeCamera()
        pick(.zero)
    }

    func reset() {
        azimuth = 0
        elevation = .pi / 4
        radius = 2000 * Float(2).squareRoot()
        drag = .zero
        pinch = 1
        placeCamera()
        pick(.zero)
    }

    private func placeCamera() {
        let horizontal = radius * cos(elevation)
        camera.position = focus + Vector3(horizontal * cos(azimuth), radius * sin(elevation),
                                          horizontal * sin(azimuth))
        camera.lookAt(focus)
    }

    func orbit(_ translation: SIMD2<Float>, ended: Bool) {
        let delta = (translation - drag) * 0.008
        azimuth += delta.x
        elevation = min(1.55, max(0, elevation + delta.y))
        drag = ended ? .zero : translation
        placeCamera()
    }

    func magnify(_ factor: Float, ended: Bool) {
        guard factor > 0 else { return }
        radius = min(10000, max(1000, radius * pinch / factor))
        pinch = ended ? 1 : factor
        placeCamera()
        if ended { pick(.zero) }
    }

    // Only cast on input. The full grid is a single indexed mesh.
    func pick(_ point: SIMD2<Float>) {
        raycaster.setFromCamera(point, camera: camera)
        guard let hit = raycaster.intersectObject(terrain).first else {
            marker.visible = false
            return
        }
        marker.visible = true
        marker.position = hit.point

        // Both meshes live at the scene root. Rotate local +Y onto the face
        // normal using the shortest arc quaternion. Every face points up.
        let data = terrain.geometry.data
        func corner(_ i: Int) -> Vector3 {
            data.position(at: Int(data.indices[3 * hit.faceIndex + i]))
        }
        let a = corner(1) - corner(0), b = corner(2) - corner(0)
        let normal = Vector3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
        let length = (normal * normal).sum().squareRoot()
        marker.quaternion = Quaternion(normal.z, 0, -normal.x, length + normal.y).normalized()
    }

    private static func cone() throws -> Mesh {
        let vertices = [Vertex([0, 100, 0]), Vertex([0, 0, 20]),
                        Vertex([17.3205, 0, -10]), Vertex([-17.3205, 0, -10])]
        let data = try GeometryData(vertices: vertices, indices: [1, 2, 0, 2, 3, 0, 3, 1, 0, 3, 2, 1])
        return Mesh(geometry: Geometry(data), material: MeshBasicMaterial(color: [0.02, 0.88, 1]))
    }
}

private enum HeightField {
    static let size = 256

    static func generate() -> [UInt8] {
        var heights = [UInt8](repeating: 0, count: size * size)
        for scale in [1.0, 5, 25, 125] {
            for i in heights.indices {
                let x = Double(i % size) / scale, y = Double(i / size) / scale
                let value = abs(noise(x, y, 12.34) * scale * 1.75)
                // The original accumulates into Uint8Array after each octave.
                heights[i] &+= UInt8(truncatingIfNeeded: Int(value))
            }
        }
        return heights
    }

    @MainActor
    static func mesh(_ heights: [UInt8]) throws -> Mesh {
        var vertices = [Vertex](), indices = [UInt32](), pixels = [UInt8]()
        vertices.reserveCapacity(heights.count)
        indices.reserveCapacity((size - 1) * (size - 1) * 6)
        pixels.reserveCapacity(heights.count * 4)
        func height(_ x: Int, _ y: Int) -> Float {
            Float(heights[min(size - 1, max(0, y)) * size + min(size - 1, max(0, x))])
        }
        func byte(_ value: Float) -> UInt8 {
            UInt8(clamping: Int(value.rounded(.toNearestOrEven)))
        }
        for i in heights.indices {
            let x = i % size, y = i / size
            let u = Float(x) / Float(size - 1), v = Float(y) / Float(size - 1)
            let h = Float(heights[i])
            let position = Vector3((u - 0.5) * 7500, h * 10, (v - 0.5) * 7500)
            vertices.append(Vertex(position, normal: [0, 1, 0], uv: [u, 1 - v]))
            if x < size - 1 && y < size - 1 {
                let a = UInt32(i), b = a + UInt32(size)
                indices += [a, b, a + 1, b, b + 1, a + 1]
            }

            // Bake the directional light into the sRGB map, clamping edge samples.
            let dx = height(x - 2, y) - height(x + 2, y)
            let dz = height(x, y - 2) - height(x, y + 2)
            let shade = (dx + 2 + dz) / (3 * (dx * dx + 4 + dz * dz)).squareRoot()
            let gain = 0.5 + h * 0.007
            pixels += [byte((96 + shade * 128) * gain), byte((32 + shade * 96) * gain),
                       byte(shade * 96 * gain), 255]
        }
        let texture = try Texture.image(width: size, height: size, rgba: pixels)
        let data = try GeometryData(vertices: vertices, indices: indices)
        return Mesh(geometry: Geometry(data), material: MeshBasicMaterial(map: texture))
    }

    // Ken Perlin's improved noise as used by Three.js.
    private static let permutation: [Int] = [
        151, 160, 137, 91, 90, 15, 131, 13, 201, 95, 96, 53, 194, 233, 7, 225,
        140, 36, 103, 30, 69, 142, 8, 99, 37, 240, 21, 10, 23, 190, 6, 148,
        247, 120, 234, 75, 0, 26, 197, 62, 94, 252, 219, 203, 117, 35, 11, 32,
        57, 177, 33, 88, 237, 149, 56, 87, 174, 20, 125, 136, 171, 168, 68, 175,
        74, 165, 71, 134, 139, 48, 27, 166, 77, 146, 158, 231, 83, 111, 229, 122,
        60, 211, 133, 230, 220, 105, 92, 41, 55, 46, 245, 40, 244, 102, 143, 54,
        65, 25, 63, 161, 1, 216, 80, 73, 209, 76, 132, 187, 208, 89, 18, 169,
        200, 196, 135, 130, 116, 188, 159, 86, 164, 100, 109, 198, 173, 186, 3, 64,
        52, 217, 226, 250, 124, 123, 5, 202, 38, 147, 118, 126, 255, 82, 85, 212,
        207, 206, 59, 227, 47, 16, 58, 17, 182, 189, 28, 42, 223, 183, 170, 213,
        119, 248, 152, 2, 44, 154, 163, 70, 221, 153, 101, 155, 167, 43, 172, 9,
        129, 22, 39, 253, 19, 98, 108, 110, 79, 113, 224, 232, 178, 185, 112, 104,
        218, 246, 97, 228, 251, 34, 242, 193, 238, 210, 144, 12, 191, 179, 162, 241,
        81, 51, 145, 235, 249, 14, 239, 107, 49, 192, 214, 31, 181, 199, 106, 157,
        184, 84, 204, 176, 115, 121, 50, 45, 127, 4, 150, 254, 138, 236, 205, 93,
        222, 114, 67, 29, 24, 72, 243, 141, 128, 195, 78, 66, 215, 61, 156, 180,
    ]

    private static func noise(_ x: Double, _ y: Double, _ z: Double) -> Double {
        func fade(_ t: Double) -> Double { t * t * t * (t * (t * 6 - 15) + 10) }
        func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { (1 - t) * a + t * b }
        func p(_ i: Int) -> Int { permutation[i & 255] }
        let ix = Int(x), iy = Int(y), iz = Int(z)
        let dx = x - Double(ix), dy = y - Double(iy), dz = z - Double(iz)
        let u = fade(dx), v = fade(dy)
        func gradient(_ i: Int, _ j: Int, _ k: Int) -> Double {
            let h = p(p(p(ix + i) + iy + j) + iz + k) & 15
            let a = dx - Double(i), b = dy - Double(j), c = dz - Double(k)
            let first = h < 8 ? a : b
            let second = h < 4 ? b : (h == 12 || h == 14 ? a : c)
            return (h & 1 == 0 ? first : -first) + (h & 2 == 0 ? second : -second)
        }
        func plane(_ k: Int) -> Double {
            let low = mix(gradient(0, 0, k), gradient(1, 0, k), u)
            let high = mix(gradient(0, 1, k), gradient(1, 1, k), u)
            return mix(low, high, v)
        }
        return mix(plane(0), plane(1), fade(dz))
    }
}
