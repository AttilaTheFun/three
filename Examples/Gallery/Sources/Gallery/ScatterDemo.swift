import Foundation
import Metal
import Three

/// webgl_instancing_scatter. Stems and blossoms share each sample's pose
/// and lifecycle, but use separate glTF materials and instance buffers.
@MainActor final class ScatterDemo {
    static let capacity = 2000
    let scene = Scene()
    let camera = PerspectiveCamera(fov: 60, near: 0.1, far: 100)
    private let stems, blossoms: InstancedMesh
    private let area, byUV: MeshSurfaceSampler
    private let random = GalleryRandom(seed: 2026)
    private let dummy = Object3D()
    private var ages = [Float](repeating: 0, count: capacity)
    private var poses = [Matrix4](repeating: Matrix4(), count: capacity)
    private var color: (any MTLTexture)?
    private var lastFrame = -1
    private var dirty = true
    private var playback = 0.0
    private var lastTime: Double?
    private var drag = SIMD2<Float>.zero
    private var pinch: Float = 1
    private var turn: Float = 0
    private var tilt: Float = 0
    private var zoom: Float = 1
    var paused = false
    var count: Int {
        get { stems.count }
        set {
            if newValue > count { dirty = true }
            stems.count = newValue
            blossoms.count = newValue
        }
    }
    private(set) var weighted = false

    init(page: URL?) async throws {
        let data = try await GalleryAssets.load("Flower.glb", page: page)
        let model = try await GLTFLoader(shading: .metallicRoughness).load(data)
        func part(_ name: String) throws -> InstancedMesh {
            guard let mesh = model.nodes.first(where: { $0.name == name })?.children.first as? Mesh else {
                throw GLTFError.malformed("Missing flower " + name)
            }
            return try InstancedMesh(geometry: mesh.geometry, material: mesh.material, count: Self.capacity)
        }
        stems = try part("Stem")
        blossoms = try part("Blossom")
        let palette = [0xF20587, 0xF2D479, 0xF2C879, 0xF2B077, 0xF24405].map(Self.linear)
        for index in 0..<Self.capacity {
            try blossoms.setColorAt(index, palette[Int(random.next() * Double(palette.count))])
        }

        let knot = try TorusKnotGeometry(radius: 10, tube: 3, tubularSegments: 100, radialSegments: 16)
        let surface = Mesh(geometry: knot, material: MeshLambertMaterial(color: Self.linear(0xfff784)))
        area = try MeshSurfaceSampler(surface)
        byUV = try MeshSurfaceSampler(surface, weightAttribute: .uv)
        let light = PointLight(color: Self.linear(0xaa8899), intensity: 2.5, decay: 0)
        light.position = [50, -25, 75]
        scene.add(light)
        scene.add(AmbientLight(intensity: 3))
        scene.add(stems)
        scene.add(blossoms)
        scene.add(surface)
        resample(weighted: false)
    }

    private static func linear(_ rgb: Int) -> Vector3 {
        func channel(_ shift: Int) -> Float {
            let v = Float((rgb >> shift) & 255) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return [channel(16), channel(8), channel(0)]
    }

    func resample(weighted: Bool) {
        self.weighted = weighted
        dirty = true
        for i in ages.indices {
            ages[i] = Float(random.next())
            place(i)
        }
    }

    private func place(_ index: Int) {
        let sample = (weighted ? byUV : area).sample(using: random.next)
        dummy.position = sample.position
        dummy.lookAt(sample.position + sample.normal)
        dummy.updateMatrixWorld()
        poses[index] = dummy.matrix
    }

    private func advance() {
        for i in 0..<count {
            ages[i] = Float(Double(ages[i]) + 0.005)
            if ages[i] >= 1 {
                ages[i] = 0.001
                place(i)
            }
        }
    }

    private func updateInstances() throws {
        for i in 0..<count {
            let t = 1 - 2 * min(ages[i], 1 - ages[i])
            let scale = 7 * max(0.00001, 1 - t * t * t)
            let pose = poses[i]
            // Include the imported flower's half-turn around X in its scale.
            let matrix = Matrix4(pose.x * scale, pose.y * -scale, pose.z * -scale, pose.w)
            try stems.setMatrixAt(i, matrix)
            try blossoms.setMatrixAt(i, matrix)
        }
    }

    func orbit(_ translation: SIMD2<Float>, ended: Bool) {
        let delta = (translation - drag) * 0.008
        turn -= delta.x
        tilt = min(0.94, max(-2.16, tilt + delta.y))
        drag = ended ? .zero : translation
    }

    func magnify(_ factor: Float, ended: Bool) {
        guard factor > 0 else { return }
        zoom = min(1.5, max(0.55, zoom * pinch / factor))
        pinch = ended ? 1 : factor
    }

    func reset() {
        turn = 0
        tilt = 0
        zoom = 1
        drag = .zero
        pinch = 1
    }

    func prepare(time: Double, fixed: Bool, target: RenderTarget) throws -> RenderTarget {
        // The original advances by 0.005 per frame. Use 60 simulation steps
        // per second on variable-refresh displays and in fixed-time captures.
        if fixed {
            guard time.isFinite && time >= 0 && time < Double(Int.max / 60) else {
                throw RenderError.invalidTarget("Invalid animation time")
            }
            playback = time
        } else if let lastTime, !paused {
            playback += min(0.1, max(0, time - lastTime))
        }
        lastTime = time
        let frame = Int((playback * 60).rounded())
        if lastFrame < frame { dirty = true }
        while lastFrame < frame {
            advance()
            lastFrame += 1
        }
        if dirty {
            try updateInstances()
            dirty = false
        }
        scene.rotation.x = sin(Float(playback / 4))
        scene.rotation.y = sin(Float(playback / 2))
        camera.aspect = Float(target.width) / Float(target.height)
        let radius = 25 * sqrt(Float(3)) * zoom * max(1, 0.93 / camera.aspect)
        let angle = Float.pi / 4 + turn, elevation = asin(1 / sqrt(Float(3))) + tilt
        camera.position = [radius * sin(angle) * cos(elevation), radius * sin(elevation),
                           radius * cos(angle) * cos(elevation)]
        camera.far = max(100, radius + 30)
        camera.lookAt(.zero)
        let output = try antialias(target)
        output.pass.colorAttachments[0].clearColor = MTLClearColorMake(227.0/255, 148.0/255, 105.0/255, 1)
        return output
    }

    private func antialias(_ target: RenderTarget) throws -> RenderTarget {
        guard let output = target.pass.colorAttachments[0].texture, output.sampleCount == 1,
              target.device.supportsTextureSampleCount(4) else { return target }
        if color?.width != target.width || color?.height != target.height ||
           color?.pixelFormat != output.pixelFormat || color?.device !== target.device {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: output.pixelFormat, width: target.width, height: target.height, mipmapped: false)
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = 4
            descriptor.storageMode = .private
            descriptor.usage = .renderTarget
            color = target.device.makeTexture(descriptor: descriptor)
        }
        guard let color else { return target }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].resolveTexture = output
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        return try RenderTarget(queue: target.queue, pass: pass, drawable: target.drawable)
    }
}
