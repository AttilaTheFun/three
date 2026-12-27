import Three

/// Three.js r188 webgl_geometry_cube at a reference cadence of 60 frames/s.
@MainActor
final class CubeDemo {
    let scene = Scene()
    let camera = PerspectiveCamera(fov: 70, aspect: 1, near: 0.1, far: 100)
    let cube: Mesh

    init(texture: Texture) {
        cube = Mesh(geometry: BoxGeometry(), material: MeshBasicMaterial(map: texture))
        camera.position.z = 2
        scene.add(cube)
    }

    func update(time: Double, width: Int, height: Int) {
        camera.aspect = Float(width) / Float(height)
        cube.rotation.x = Float(time) * 0.3
        cube.rotation.y = Float(time) * 0.6
    }

    @discardableResult
    func draw(time: Double, target: RenderTarget, renderer: Renderer) throws -> Bool {
        update(time: time, width: target.width, height: target.height)
        return try renderer.render(scene, camera: camera, into: target)
    }

    /// Original, asymmetric crate texture. The corner marks make flips visible.
    static func crate() throws -> Texture {
        var pixels = [UInt8]()
        for y in 0..<128 {
            for x in 0..<128 {
                let edge = min(x, y, 127 - x, 127 - y)
                let brace = abs(x - y)
                let grain = (x * 37 + y * 7 + (x * y) % 13) % 18
                let shade = edge < 2 || edge == 13 || brace == 7 || (edge > 13 && brace > 7 && x % 25 < 2)
                var rgb = [137 + grain, 72 + grain, 36 + grain]
                if shade { rgb = [75, 33, 17] }
                else if edge < 13 || brace < 7 { rgb = [202 + grain, 134 + grain, 67 + grain] }
                if x >= 17 && x < 35 && y >= 17 && y < 35 { rgb = [248, 62, 30] }
                if x >= 93 && x < 111 && y >= 17 && y < 35 { rgb = [33, 180, 232] }
                if x >= 17 && x < 35 && y >= 93 && y < 111 { rgb = [250, 217, 52] }
                pixels += [UInt8(rgb[0]), UInt8(rgb[1]), UInt8(rgb[2]), 255]
            }
        }
        return try Texture.image(width: 128, height: 128, rgba: pixels)
    }
}
