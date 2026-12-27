import Foundation
import Metal
import Three

/// A port of webgl_materials_envmaps_hdr. The panorama, sky and two room
/// environments are prefiltered offline and bundled with the gallery.
@MainActor final class EnvironmentDemo {
    enum Lighting: String, CaseIterable {
        case venice = "Venice", studio = "Studio", daylight = "Daylight", debug = "DebugRoom"
        var title: String { self == .debug ? "Test room" : rawValue }
        var next: Self {
            switch self {
            case .venice: .studio
            case .studio: .daylight
            case .daylight: .debug
            case .debug: .venice
            }
        }
    }

    let scene = Scene()
    let camera = PerspectiveCamera(fov: 40, near: 1, far: 1000)
    let material = MeshStandardMaterial()
    let knot: Mesh
    let sky = Mesh(geometry: BoxGeometry(800, 800, 800), material: SkyMaterial())
    var exposure: Float = 1
    var paused = false
    private(set) var lighting = Lighting.venice
    private let page: URL?
    private var environment: [UInt8]
    private weak var prepared: Renderer?
    private var azimuth: Float = 0
    private var elevation: Float = 0
    private var zoom: Float = 1
    private var drag = SIMD2<Float>.zero
    private var pinch: Float = 1
    private var lastTime: Double?

    init(page: URL?) async throws {
        self.page = page
        environment = try await GalleryAssets.environment(Lighting.venice.rawValue + ".png", page: page)
        material.metalness = 1
        material.roughness = 0.1
        let geometry = try TorusKnotGeometry(radius: 18, tube: 8, tubularSegments: 150, radialSegments: 20)
        knot = Mesh(geometry: geometry, material: material)
        scene.add(knot)
        sky.renderOrder = -1
        scene.add(sky)
    }

    func select(_ lighting: Lighting) async throws {
        guard lighting != self.lighting else { return }
        let next = try await GalleryAssets.environment(lighting.rawValue + ".png", page: page)
        try Task.checkCancellation()
        environment = next
        self.lighting = lighting
        prepared = nil
    }

    func orbit(_ translation: SIMD2<Float>, ended: Bool) {
        let delta = (translation - drag) * 0.008
        azimuth -= delta.x
        elevation = min(1.54, max(-1.54, elevation + delta.y))
        drag = ended ? .zero : translation
    }

    func magnify(_ factor: Float, ended: Bool) {
        guard factor > 0 else { return }
        zoom = min(3, max(0.6, zoom * factor / pinch))
        pinch = ended ? 1 : factor
    }

    func resetView() {
        azimuth = 0
        elevation = 0
        zoom = 1
        drag = .zero
        pinch = 1
        knot.rotation.y = 0
    }

    func update(time: Double, target: RenderTarget, renderer: Renderer) throws {
        if renderer !== prepared {
            try renderer.setEnvironment(rgba16Float: environment)
            renderer.toneMapping = .acesFilmic
            prepared = renderer
        }
        renderer.toneMappingExposure = exposure
        camera.aspect = Float(target.width) / Float(target.height)
        let distance = 120 * max(1, 0.94 / camera.aspect) / zoom
        let horizontal = distance * cos(elevation)
        camera.position = [horizontal * sin(azimuth), distance * sin(elevation), horizontal * cos(azimuth)]
        camera.lookAt(.zero)
        sky.position = camera.position
        if !paused { knot.rotation.y += Float(max(0, time - (lastTime ?? 0))) * 0.3 }
        lastTime = time
    }
}
