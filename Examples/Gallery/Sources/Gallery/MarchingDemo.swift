import Foundation
import Metal
import Three

/// webgl_marchingcubes. Sample the same moving field at an absolute time
/// for captures, or integrate the clock at the chosen speed for playback.
@MainActor final class MarchingDemo {
    struct Settings: Equatable {
        var speed = 1.0
        var balls = 10.0
        var resolution = 48.0
        var isolation = 80.0
        var floor = true
        var wallX = false
        var wallZ = false
    }

    enum Finish: String, CaseIterable {
        case shiny = "Shiny", silver = "Silver", flat = "Lambert"

        var next: Self {
            switch self {
            case .shiny: .silver
            case .silver: .flat
            case .flat: .shiny
            }
        }
    }

    let scene = Scene()
    let camera = PerspectiveCamera(fov: 45, near: 1, far: 10000)
    var paused = false
    var settings = Settings()
    var finish = Finish.shiny {
        didSet { mesh?.material = material }
    }

    private let shiny = MeshStandardMaterial(color: galleryColor(0x9c0000))
    private let silver = MeshStandardMaterial()
    private let flat = MeshLambertMaterial()
    private var material: Material {
        switch finish {
        case .shiny: shiny
        case .silver: silver
        case .flat: flat
        }
    }

    private let environment: [UInt8]
    private weak var prepared: Renderer?
    private struct Frame: Equatable {
        let width, height: Int
        let pose: SIMD3<Float>
        let finish: Finish
        let settings: Settings
        let elapsed: Double
    }
    private var submitted: Frame?
    private weak var submittedQueue: (any MTLCommandQueue)?
    private var field: MarchingCubes
    private var mesh: Mesh?
    private var lastTime: Double?
    private var elapsed = 0.0
    private var sampled: Double?
    private var previous: Settings?
    private var azimuth = atan2(Float(-500), 1500)
    private var elevation = atan2(Float(500), Float(2_500_000).squareRoot())
    private var distance = Float(2_750_000).squareRoot()
    private var drag = SIMD2<Float>.zero
    private var pinch: Float = 1

    init(page: URL?) async throws {
        field = try MarchingCubes(resolution: Int(Settings().resolution))
        environment = try await GalleryAssets.environment("Castle.png", page: page)
        shiny.metalness = 1
        shiny.roughness = 0.1
        silver.metalness = 1
        silver.roughness = 0.23

        let sun = DirectionalLight(intensity: 3)
        sun.position = [0.5, 0.5, 1]
        let point = PointLight(color: galleryColor(0xff7c00), intensity: 3, decay: 0)
        point.position = [0, 0, 100]
        scene.add(sun)
        scene.add(point)
        scene.add(AmbientLight(color: galleryColor(0x323232), intensity: 3))
    }

    func orbit(_ translation: SIMD2<Float>, ended: Bool) {
        let delta = (translation - drag) * 0.008
        azimuth -= delta.x
        elevation = min(1.56, max(-1.56, elevation + delta.y))
        drag = ended ? .zero : translation
    }

    func magnify(_ factor: Float, ended: Bool) {
        guard factor > 0 else { return }
        distance = min(5000, max(500, distance * pinch / factor))
        pinch = ended ? 1 : factor
    }

    func reset() {
        settings = Settings()
        finish = .shiny
        elapsed = 0
        lastTime = nil
        azimuth = atan2(-500, 1500)
        elevation = atan2(500, Float(2_500_000).squareRoot())
        distance = Float(2_750_000).squareRoot()
    }

    private func rebuild(_ t: Double) throws {
        let count = Int(settings.balls)
        let resolution = Int(settings.resolution)
        if resolution != field.resolution { field = try MarchingCubes(resolution: resolution) }
        else { field.reset() }
        let strength = 1.2 / ((sqrt(Double(count)) - 1) / 4 + 1)
        for j in 0..<count {
            let i = Double(j)
            let x = sin(i + 1.26 * t * (1.03 + 0.5 * cos(0.21 * i))) * 0.27 + 0.5
            let y = abs(cos(i + 1.12 * t * cos(1.22 + 0.1424 * i))) * 0.77
            let z = cos(i + 1.32 * t * 0.1 * sin(0.92 + 0.53 * i)) * 0.27 + 0.5
            field.addBall([x, y, z], strength: strength, subtract: 12)
        }
        if settings.floor { field.addPlane(.y, strength: 2, subtract: 12) }
        if settings.wallZ { field.addPlane(.z, strength: 2, subtract: 12) }
        if settings.wallX { field.addPlane(.x, strength: 2, subtract: 12) }
        guard let data = try field.surface(isolation: Float(settings.isolation), triangleLimit: 300_000) else {
            mesh?.visible = false
            return
        }
        if let mesh {
            mesh.geometry.data = data
            mesh.visible = true
        } else {
            let surface = Mesh(geometry: Geometry(data), material: material)
            surface.scale = Vector3(repeating: 700)
            scene.add(surface)
            mesh = surface
        }
    }

    /// Keep the last presented image while paused. An edit, orbit or resize
    /// still draws once. Deterministic captures and benchmark runs draw every
    /// sample, even when the requested time happens to be the same.
    func render(time: Double, fixed: Bool, target: RenderTarget, renderer: Renderer) throws -> Bool {
        try update(time: time, fixed: fixed, target: target, renderer: renderer)
        let frame = Frame(width: target.width, height: target.height, pose: [azimuth, elevation, distance],
                          finish: finish, settings: settings, elapsed: elapsed)
        if !fixed, submittedQueue === target.queue, submitted == frame { return false }
        guard try renderer.render(scene, camera: camera, into: target) else { return false }
        submittedQueue = target.queue
        submitted = frame
        return true
    }

    func update(time: Double, fixed: Bool, target: RenderTarget, renderer: Renderer) throws {
        if renderer !== prepared {
            try renderer.setEnvironment(rgba16Float: environment)
            prepared = renderer
            submitted = nil
        }
        if fixed { elapsed = time * 0.5 }
        else if !paused, let lastTime {
            elapsed += min(0.1, max(0, time - lastTime)) * settings.speed * 0.5
        }
        lastTime = time
        if sampled != elapsed || previous != settings {
            try rebuild(elapsed)
            sampled = elapsed
            previous = settings
        }

        camera.aspect = Float(target.width) / Float(target.height)
        // Leave room for the outer blobs in portrait while retaining the
        // original camera on square and landscape canvases.
        let orbitDistance = distance * max(1, 0.94 / camera.aspect)
        let radius = orbitDistance * cos(elevation)
        camera.position = [radius * sin(azimuth), orbitDistance * sin(elevation), radius * cos(azimuth)]
        camera.lookAt(.zero)
        let gray = 5.0 / 255
        target.pass.colorAttachments[0].clearColor = MTLClearColorMake(gray, gray, gray, 1)
    }
}
