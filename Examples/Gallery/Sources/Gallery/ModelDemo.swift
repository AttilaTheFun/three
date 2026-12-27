import Foundation
import Metal
import Three

enum GalleryAssets {
    static func environment(_ name: String, page: URL?) async throws -> [UInt8] {
        try await decodeEnvironment(load(name, page: page))
    }

    /// The two vertically stacked PNG planes are the low and high bytes of
    /// the RGB half-float values. The background uses a separate, sharper map.
    static func decodeEnvironment(_ data: Data) throws -> [UInt8] {
        let image = try DecodedImage(data: data)
        guard image.width == 768, image.height == 2016 else { throw AssetError.invalidDimension }
        let size = image.pixels.count / 2
        var result = [UInt8](repeating: 0, count: size * 2)
        image.pixels.withUnsafeBufferPointer { source in
            result.withUnsafeMutableBufferPointer { output in
                for i in stride(from: 0, to: size, by: 4) {
                    for c in 0..<3 {
                        output[2 * (i + c)] = source[i + c]
                        output[2 * (i + c) + 1] = source[size + i + c]
                    }
                    output[2 * i + 7] = 0x3c
                }
            }
        }
        return result
    }

    static func load(_ name: String, page: URL?) async throws -> Data {
        #if os(WASI)
        guard let page, let url = URL(string: "assets/" + name, relativeTo: page)?.absoluteURL else {
            throw GLTFError.malformed("Missing page URL")
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        return data
        #else
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: name, withExtension: nil, subdirectory: "Assets") else {
            throw GLTFError.malformed("Missing bundled asset " + name)
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
        #endif
    }
}

@MainActor
final class ModelDemo {
    let model: GLTF
    let camera: Camera
    private var prepared: Renderer?
    private var environment: [UInt8]?
    let mixer: AnimationMixer?
    private var yaw: Float = 0, pitch: Float = 0, zoom: Float = 1
    private var desiredYaw: Float = 0, desiredPitch: Float = 0, desiredZoom: Float = 1
    private var drag = SIMD2<Float>.zero
    private var pinch: Float = 1
    private var lastFrame: Double?
    private var playback: Double = 0
    var paused = false
    private let inline: Bool
    var backdrop = MTLClearColorMake(0.7, 0.85, 1, 1)

    func resume() { lastFrame = nil }

    func orbit(x: Float, y: Float, ended: Bool) {
        let offset = SIMD2(x, y)
        let delta = (offset - drag) * 0.008
        desiredYaw -= delta.x
        desiredPitch = min(1.28, max(-0.65, desiredPitch + delta.y))
        drag = ended ? .zero : offset
    }

    func magnify(_ factor: Float, ended: Bool) {
        desiredZoom = min(2.7, max(0.65, desiredZoom * factor / pinch))
        pinch = ended ? 1 : max(factor, 0.001)
    }

    func reset() {
        desiredYaw = 0
        desiredPitch = 0
        desiredZoom = 1
    }

    private func updateOrbit(time: Double, camera: PerspectiveCamera) throws {
        let elapsed = max(0, time - (lastFrame ?? time))
        lastFrame = time
        if !paused { playback += elapsed }
        let k = 1 - exp(-14 * Float(elapsed))
        yaw += (desiredYaw - yaw) * k
        pitch += (desiredPitch - pitch) * k
        zoom += (desiredZoom - zoom) * k
        let azimuth = yaw + atan2(Float(5), 8)
        let elevation = pitch + atan2(Float(1.3), sqrt(Float(89)))
        let center = Vector3(0, 0.7, 0)
        let distance = sqrt(Float(90.69)) * max(inline ? 1.12 : 1.26, 1.13 / camera.aspect) / zoom
        let horizontal = cos(elevation) * distance
        camera.position = center + Vector3(horizontal * sin(azimuth), distance * sin(elevation), horizontal * cos(azimuth))
        camera.lookAt(center)
        // Camera changes still need a frame while paused. Only a new pose
        // needs fresh joint matrices and skinned vertex buffers.
        if let mixer, mixer.time != playback { try mixer.setTime(playback) }
    }

    init(page: URL?, tokyo: Bool, inline: Bool = false) async throws {
        self.inline = inline
        // Overlap the requests, then decode one image at a time.
        async let daylightData = tokyo ? GalleryAssets.load("Daylight.png", page: page) : nil
        async let skyData = tokyo && !inline ? GalleryAssets.load("Sky.png", page: page) : nil
        let data = try await GalleryAssets.load(tokyo ? "Tokyo.glb" : "Swatches.glb", page: page)
        model = try await GLTFLoader(shading: tokyo ? .metallicRoughness : .baseColor).load(data)
        if tokyo {
            environment = try await daylightData.map(GalleryAssets.decodeEnvironment)
            camera = PerspectiveCamera(fov: 40, near: 1, far: 100)
            camera.position = [5, 2, 8]
            camera.lookAt([0, 0.7, 0])
            model.scene.position = [1, 1, 0]
            model.scene.scale = Vector3(repeating: 0.01)
            // On the website the scene shares the page background.
            if let skyData = try await skyData {
                let image = try DecodedImage(data: skyData)
                let skyMaterial = SkyMaterial()
                skyMaterial.map = try Texture(width: image.width, height: image.height, rgba: image.pixels)
                let sky = Mesh(geometry: BoxGeometry(8000, 8000, 8000), material: skyMaterial)
                sky.renderOrder = -1
                model.scene.add(sky)
            }
            mixer = AnimationMixer(model)
            try mixer?.play()
        } else {
            camera = OrthographicCamera()
            mixer = nil
        }
    }

    func update(time: Double, target: RenderTarget, interactive: Bool = false) throws {
        if let camera = camera as? PerspectiveCamera {
            camera.aspect = Float(target.width) / Float(target.height)
            target.pass.colorAttachments[0].clearColor = backdrop
            if interactive { try updateOrbit(time: time, camera: camera) }
            else { try mixer?.setTime(time) }
        }
    }

    func prepare(renderer: Renderer) throws {
        if let environment, prepared !== renderer {
            try renderer.setEnvironment(rgba16Float: environment)
            renderer.toneMapping = .acesFilmic
            prepared = renderer
        }
    }

    @discardableResult
    func draw(time: Double, target: RenderTarget, renderer: Renderer, interactive: Bool) throws -> Bool {
        try prepare(renderer: renderer)
        try update(time: time, target: target, interactive: interactive)
        return try renderer.render(model.scene, camera: camera, into: target)
    }
}
