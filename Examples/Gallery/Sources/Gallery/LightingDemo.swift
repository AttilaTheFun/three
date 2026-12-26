import Three

/// The side strips show one layer each. The center has both layers in
/// front of a green Lambert surface, with a masked object in the foreground.
@MainActor
final class LightingDemo {
    let scene = Scene()
    let camera = OrthographicCamera()

    init() throws {
        camera.position.z = 5
        let group = Group(), inner = Group()
        group.scale.x = -1
        scene.add(group)
        group.add(inner)
        let sun = DirectionalLight(intensity: .pi * 0.75)
        sun.position = [0, 0, 1]
        scene.add(sun)
        scene.add(AmbientLight(intensity: .pi * 0.25))
        let box = BoxGeometry()
        let base = Mesh(geometry: box, material: MeshLambertMaterial(color: [0, 1, 0]))
        base.scale = [1.75, 1.75, 0.1]
        inner.add(base)
        func layer(_ color: Vector3, x: Float, z: Float) -> Mesh {
            let mesh = Mesh(geometry: box, material: MeshBasicMaterial(color: color))
            mesh.material.alphaMode = .blend
            mesh.material.opacity = 128 / 255
            mesh.position = [x, 0, z]
            inner.add(mesh)
            return mesh
        }
        let front = layer([1, 0, 0], x: -0.25, z: 2)
        let back = layer([0, 0, 1], x: 0.25, z: 1)
        let mask = layer([1, 1, 1], x: 0, z: 3)
        mask.material.alphaMode = .mask(cutoff: 0.6)
        let raycaster = Raycaster()
        raycaster.setFromCamera([0.125, 0.0625], camera: camera)
        let hits = raycaster.intersectObject(scene)
        // Raycasting sees the triangles, including masked surfaces.
        guard hits.map({ $0.object.id }) == [mask.id, front.id, back.id, base.id] else {
            throw RenderError.commandFailed("Incorrect object order in orthographic picking")
        }
    }
}
