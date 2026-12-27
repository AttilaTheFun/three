import Foundation
import Metal
import Three

/// Port of webgl_postprocessing_unreal_bloom_selective. The dark material
/// preserves occlusion when drawing only the spheres selected for glow.
@MainActor final class BloomDemo {
    let scene = Scene()
    let camera = PerspectiveCamera(fov: 40, near: 1, far: 200)
    private let ray = Raycaster()
    private let bright = Layers(mask: 2)
    private let dark = MeshBasicMaterial(color: .zero)
    private var spheres = [(mesh: Mesh, material: Material)]()
    private let room: [UInt8]
    private var base: RenderTarget?
    private var selected: RenderTarget?
    private var bloom: UnrealBloomPass?
    private weak var prepared: Renderer?
    private var angle: Float = 0
    private var elevation: Float = 0
    private var distance: Float = 20
    private var drag = SIMD2<Float>.zero
    private var pinch: Float = 1
    var strength: Float = 1
    var threshold: Float = 0
    var radius: Float = 0.5
    var exposure: Float = 1
    private(set) var draws = 0
    var resolution: String? {
        guard let base else { return nil }
        return "\(base.width) × \(base.height)"
    }
    private var selectionVersion = 0
    private struct Frame: Equatable {
        let width, height, selection: Int
        let compact: Bool
        let pose: SIMD3<Float>
        let settings: SIMD4<Float>
    }
    private var lastFrame: Frame?

    init(page: URL?) async throws {
        room = try await GalleryAssets.environment("Studio.png", page: page)
        let shape = try IcosahedronGeometry(detail: 15)
        // MathUtils.seededRandom(2026) followed by the original nine draws per
        // object. Use double precision until storing the material and pose.
        var seed: UInt32 = 2026
        func random() -> Double {
            seed &+= 0x6D2B79F5
            var t = (seed ^ (seed >> 15)) &* (seed | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return Double(t ^ (t >> 14)) / 4294967296
        }
        _ = random()
        for _ in 0..<50 {
            let hue = random(), light = 0.05 + random() * 0.2
            func channel(_ offset: Double) -> Float {
                let k = (offset + hue * 12).truncatingRemainder(dividingBy: 12)
                return Float(light - 0.7 * light * max(-1, min(1, k - 3, 9 - k)))
            }
            let material = MeshStandardMaterial(color: [channel(0), channel(8), channel(4)])
            material.metalness = 1
            let mesh = Mesh(geometry: shape, material: material)
            let axis = SIMD3(random(), random(), random()) * 10 - SIMD3(repeating: 5)
            mesh.position = Vector3(axis * ((random() * 4 + 2) / sqrt((axis * axis).sum())))
            mesh.scale = Vector3(repeating: Float(random() * random() + 0.5))
            if random() < 0.25 { mesh.layers.enable(1) }
            spheres.append((mesh, material))
            scene.add(mesh)
        }
    }

    func toggle(_ point: SIMD2<Float>) {
        ray.setFromCamera(point, camera: camera)
        if let hit = ray.intersectObject(scene).first {
            hit.object.layers.toggle(1)
            selectionVersion &+= 1
        }
    }

    func orbit(_ translation: SIMD2<Float>, ended: Bool) {
        let delta = (translation - drag) * 0.008
        angle -= delta.x
        elevation = min(1.56, max(0, elevation + delta.y))
        drag = ended ? .zero : translation
    }

    func magnify(_ factor: Float, ended: Bool) {
        guard factor > 0 else { return }
        distance = min(100, max(1, distance * pinch / factor))
        pinch = ended ? 1 : factor
    }

    func resetView() {
        angle = 0
        elevation = 0
        distance = 20
        drag = .zero
        pinch = 1
    }

    /// Like the reference, this static example draws in response to changes.
    /// Only remember a pose once a frame slot was actually granted.
    func render(into target: RenderTarget, renderer: Renderer, compact: Bool, continuous: Bool) throws -> Bool {
        let frame = Frame(width: target.width, height: target.height, selection: selectionVersion, compact: compact,
                          pose: [angle, elevation, distance], settings: [strength, threshold, radius, exposure])
        if !continuous, lastFrame == frame, base?.queue === target.queue, prepared === renderer { return false }
        guard try renderer.render(into: target, encode: { command in
            try encode(into: target, renderer: renderer, command: command, compact: compact)
        }) else { return false }
        lastFrame = frame
        return true
    }

    func encode(into target: RenderTarget, renderer: Renderer, command: any MTLCommandBuffer,
                compact: Bool = false) throws {
        if prepared !== renderer {
            try renderer.setEnvironment(rgba16Float: room)
            prepared = renderer
        }
        if base?.queue !== target.queue { bloom = try UnrealBloomPass(queue: target.queue) }
        guard let bloom else { throw RenderError.commandFailed("Bloom unavailable") }
        bloom.maximumPixelCount = compact ? 800 * 600 : nil
        let size = try bloom.resolution(width: target.width, height: target.height)
        if base?.queue !== target.queue || base?.width != size.width || base?.height != size.height {
            let samples = target.device.supportsTextureSampleCount(4) ? 4 : 1
            let full = try RenderTarget.hdr(queue: target.queue, width: size.width, height: size.height, samples: samples)
            selected = try RenderTarget.hdr(queue: target.queue, width: size.width, height: size.height)
            base = full
        }
        guard let base, let selected, let image = base.colorTexture, let source = selected.colorTexture
        else { throw RenderError.commandFailed("Bloom targets unavailable") }
        camera.aspect = Float(target.width) / Float(target.height)
        let d = distance * max(1, 0.9 / camera.aspect)
        camera.position = [d * sin(angle) * cos(elevation), d * sin(elevation), d * cos(angle) * cos(elevation)]
        camera.lookAt(.zero)

        do {
            for (mesh, _) in spheres where !mesh.layers.test(bright) { mesh.material = dark }
            defer { for (mesh, material) in spheres { mesh.material = material } }
            try renderer.encode(scene, camera: camera, into: selected, commandBuffer: command)
        }
        draws = renderer.drawCount
        try renderer.encode(scene, camera: camera, into: base, commandBuffer: command)
        bloom.threshold = threshold
        bloom.radius = radius
        bloom.strength = strength
        bloom.toneMapping = .neutral
        bloom.toneMappingExposure = exposure * exposure * exposure * exposure
        try bloom.encode(source, over: image, mixStrength: strength, into: target, commandBuffer: command)
        draws += renderer.drawCount + bloom.drawCount
    }
}
