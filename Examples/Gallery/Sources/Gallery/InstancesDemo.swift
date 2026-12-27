import Foundation
import Metal
import Three

/// Port of webgl_instancing_dynamic. Time is absolute, including palette changes.
@MainActor
final class InstancesDemo {
    let scene = Scene()
    let camera = PerspectiveCamera(fov: 60, near: 0.1, far: 100)
    let mesh: InstancedMesh
    private var seeds = [Float]()
    private var colors = [Vector3]()
    private var samples = [Double]()
    private var submitted = 0
    private let palette: [Vector3] = [[0, 1, 1], [1, 1, 0], [1, 0, 1]]

    init(count: Int) throws {
        var pixels: [UInt8] = []
        for y in 0..<32 {
            for x in 0..<32 {
                let c: UInt8 = min(x, y, 31-x, 31-y) == 0 ? 150 : 255
                pixels += [c, c, c, 255]
            }
        }
        let material = MeshLambertMaterial(map: try Texture.image(width: 32, height: 32, rgba: pixels))
        mesh = try InstancedMesh(geometry: BoxGeometry(), material: material, count: count)
        scene.add(mesh)
        let sun = DirectionalLight(intensity: 2.5)
        sun.position = [-1, 3, 2]
        scene.add(sun)
        scene.add(AmbientLight(intensity: 0.9))
        var seed: UInt32 = 123
        func random() -> Float {
            seed = seed &* 1664525 &+ 1013904223
            return Float(seed >> 8) / 16777216
        }
        let width = Int(Float(count).squareRoot().rounded(.up))
        let offset = Float(width - 1) / 2
        for i in 0..<count {
            let p = Vector3(offset - Float(i / width), 0, offset - Float(i % width))
            try mesh.setMatrixAt(i, Matrix4(position: p, quaternion: Quaternion(), scale: [1, 2, 1]))
            let s = 0.5 + random() * 0.5, l = 0.5 + random() * 0.5
            let spread = (1 - l) * s
            colors.append([l + spread, l - spread, l - spread])
            seeds.append(random())
        }
    }

    func update(time: Double, width: Int, height: Int) throws {
        let t = Float(time)
        camera.aspect = Float(width) / Float(height)
        camera.position = [sin(t / 4) * 10, 8 + cos(t / 2) * 2, cos(t / 4) * 10]
        camera.lookAt([-sin(t / 4) * 8, 0, -cos(t / 2) * 8], up: [sin(t / 400), 1, 0])
        let step = Int(max(0, t) / 3)
        let fraction = step == 0 ? 0 : 1 - cos(min(2, t - 3 * Float(step)) * .pi / 4)
        let current = palette[max(step - 1, 0) % 3], next = palette[step % 3]
        for i in 0..<mesh.count {
            var matrix = mesh.getMatrixAt(i)
            matrix.w.y = abs(sin(t * 2 + 3 * seeds[i]))
            try mesh.setMatrixAt(i, matrix)
            let p = matrix.w.xyz
            let inside = (p * p).sum() <= (75 * fraction) * (75 * fraction)
            try mesh.setColorAt(i, colors[i] * (inside ? next : current))
        }
    }

    func prepare(time: Double, target: RenderTarget) throws {
        try update(time: time, width: target.width, height: target.height)
        target.pass.colorAttachments[0].clearColor = MTLClearColorMake(173.0/255, 216.0/255, 230.0/255, 1)
    }

    @discardableResult
    func draw(time: Double, target: RenderTarget, renderer: Renderer) throws -> Bool {
        let start = ProcessInfo.processInfo.systemUptime
        try prepare(time: time, target: target)
        guard try renderer.render(scene, camera: camera, into: target) else { return false }
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        guard renderer.drawCount == 1 else { throw RenderError.commandFailed("Expected one instanced draw") }
        submitted += 1
        if (11...70).contains(submitted) { samples.append(elapsed) }
        if submitted == 70 {
            samples.sort()
            print("Three instances=\(mesh.count) cpuMedianMs=\((samples[29]+samples[30])/2) cpuP95Ms=\(samples[56]) draws=\(renderer.drawCount) staticBytes=\(renderer.uploadedBytes) transientBytes=\(renderer.transientBytes) allocations=\(renderer.transientAllocations)")
        }
        return true
    }
}
