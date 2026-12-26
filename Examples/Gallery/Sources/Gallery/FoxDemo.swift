import Foundation
import Metal
import Three

/// A variation on three.js webgl_animation_multiple. Each fox has its own
/// skeleton and player. Selecting a clip lets all three draw one deformed mesh.
@MainActor
final class FoxDemo {
    private struct Actor {
        let mixer: AnimationMixer
        let mesh: Mesh
        let geometry: Geometry
    }

    let scene = Scene()
    let camera = PerspectiveCamera(fov: 40, near: 0.1, far: 120)
    private let actors: [Actor]
    private var shared: Int?
    private var sampled: Double?
    private var lastTime: Double?
    private var playback = 0.0
    private var turn: Float = 0
    private var tilt: Float = 0
    private var zoom: Float = 1
    private var drag = SIMD2<Float>.zero
    private var pinch: Float = 1
    var paused = false
    var speed = 1.0
    var clips: [String] { actors[0].mixer.model.animations.map(\.name) }

    init(page: URL?) async throws {
        let data = try await GalleryAssets.load("Fox.glb", page: page)
        let fox = try await GLTFLoader().load(data)
        guard fox.animations.map(\.name) == ["Survey", "Walk", "Run"] else {
            throw GLTFError.malformed("Fox animation clips")
        }
        let models = try [fox, fox.clone(), fox.clone()]
        var actors = [Actor]()
        let coat = MeshLambertMaterial()
        for (index, model) in models.enumerated() {
            guard let mesh = model.nodes.first(where: { $0.name == "fox" })?.children.first as? Mesh else {
                throw GLTFError.malformed("Fox mesh")
            }
            if index == 0 { coat.map = mesh.material.map }
            mesh.material = coat
            mesh.castShadow = true
            mesh.receiveShadow = true
            let mixer = AnimationMixer(model)
            try mixer.play(index)
            model.scene.scale = Vector3(repeating: 0.014)
            model.scene.rotation.y = -1.1
            scene.add(model.scene)
            actors.append(Actor(mixer: mixer, mesh: mesh, geometry: mesh.geometry))
        }
        self.actors = actors

        let floor = Mesh(geometry: BoxGeometry(150, 0.1, 150),
                         material: MeshLambertMaterial(color: [0.36, 0.46, 0.50]))
        floor.position.y = -0.056
        floor.receiveShadow = true
        scene.add(floor)
        let key = DirectionalLight(color: [1, 0.94, 0.85], intensity: 2.6)
        key.position = [-4, 8, 3]
        key.castShadow = true
        key.shadow.mapSize = 1024
        key.shadow.camera.near = 2
        key.shadow.camera.far = 17
        key.shadow.bias = -0.00025
        key.shadow.normalBias = 0.012
        scene.add(key)
        let rim = DirectionalLight(color: [0.76, 0.91, 1], intensity: 1.7)
        rim.position = [2, 2, -6]
        scene.add(rim)
        scene.add(AmbientLight(color: [0.97, 0.98, 1], intensity: 1.65))
    }

    func synchronize(on clip: Int?) {
        if let clip, !actors.indices.contains(clip) { return }
        shared = clip
        for actor in actors {
            actor.mesh.geometry = clip.map { actors[$0].geometry } ?? actor.geometry
        }
        sampled = nil
    }

    func orbit(_ translation: SIMD2<Float>, ended: Bool) {
        let delta = (translation - drag) * 0.008
        turn -= delta.x
        tilt = min(1.0, max(-0.24, tilt + delta.y))
        drag = ended ? .zero : translation
    }

    func magnify(_ factor: Float, ended: Bool) {
        guard factor > 0 else { return }
        zoom = min(3, max(0.65, zoom * factor / pinch))
        pinch = ended ? 1 : factor
    }

    func reset() {
        turn = 0
        tilt = 0
        zoom = 1
        drag = .zero
        pinch = 1
    }

    private func frame(width: Int, height: Int) {
        let aspect = Float(width) / Float(height)
        camera.aspect = aspect
        // Keep the poses large enough to read in square previews and on phones.
        let positions: [Vector3]
        let elevation, distance: Float
        if aspect < 0.74 {
            positions = [[-0.2, 0, -2.1], [0.25, 0, 0], [-0.15, 0, 2.1]]
            elevation = 0.64
            distance = max(7.8, 4.3 / aspect)
        } else if aspect < 1.4 {
            positions = [[-1.23, 0, -0.9], [1.23, 0, -0.9], [0, 0, 1.2]]
            elevation = 0.5
            distance = max(5.7, 7.15 / aspect)
        } else {
            positions = [[-2.3, 0, 0], [0, 0, 0], [2.3, 0, 0]]
            elevation = 0.31
            distance = max(4.8, 10.0 / aspect)
        }
        for (actor, position) in zip(actors, positions) {
            actor.mixer.model.scene.position = position
        }
        let angle = min(1.48, tilt + elevation)
        let center = Vector3(0, 0.52, 0)
        let forward = Vector3(sin(turn) * cos(angle), sin(angle), cos(turn) * cos(angle))
        camera.position = center + forward * (distance / zoom)
        camera.lookAt(center)
    }

    func update(time: Double, target: RenderTarget) throws {
        frame(width: target.width, height: target.height)
        target.pass.colorAttachments[0].clearColor = MTLClearColorMake(0.72, 0.80, 0.86, 1)
        if !paused { playback += max(0, time - (lastTime ?? 0)) * speed }
        lastTime = time
        if sampled != playback {
            for (index, actor) in actors.enumerated() where shared == nil || index == shared {
                try actor.mixer.setTime(playback)
            }
            sampled = playback
        }
    }
}
