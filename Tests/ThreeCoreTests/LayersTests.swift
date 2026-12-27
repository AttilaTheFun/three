import Testing
import ThreeCore

@Test func layerMembership() {
    var layers = Layers()
    #expect(layers.isEnabled(0))
    layers.set(31)
    layers.enable(1)
    #expect(layers.mask == 0x80000002)
    layers.toggle(31)
    #expect(layers.mask == 2)
    layers.disable(33)
    #expect(!layers.isEnabled(1))
    layers.enableAll()
    #expect(layers.mask == .max)
    layers.disableAll()
    #expect(!layers.test(Layers(mask: .max)))
}

@Test @MainActor func cameraAndPickingLayers() throws {
    let scene = Scene(), camera = PerspectiveCamera()
    let parent = Mesh(geometry: BoxGeometry(), material: MeshBasicMaterial())
    let child = Mesh(geometry: parent.geometry, material: parent.material)
    let light = DirectionalLight()
    parent.position.z = -5
    child.position.z = 2
    parent.layers.set(1)
    light.layers.set(1)
    parent.add(child)
    scene.add(parent)
    scene.add(light)
    let first = try SceneSnapshot(scene, camera: camera)
    #expect(first.packets.map(\.id) == [child.id])
    #expect(first.lighting.directionalCount == 0)

    camera.layers.set(1)
    let second = try SceneSnapshot(scene, camera: camera)
    #expect(second.packets.map(\.id) == [parent.id])
    #expect(second.lighting.directionalCount == 1)
    let ray = Raycaster()
    ray.setFromCamera([0.05, -0.1], camera: camera)
    #expect(ray.intersectObject(parent).first?.object === child)
    ray.layers.set(1)
    #expect(ray.intersectObject(parent).first?.object === parent)
    ray.layers.enableAll()
    #expect(ray.intersectObject(parent).first?.object === child)
    camera.layers.enableAll()
    parent.visible = false
    #expect(try SceneSnapshot(scene, camera: camera).packets.isEmpty)
}
