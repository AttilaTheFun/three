import Testing
import ThreeCore

@Test @MainActor func pointLightSnapshots() throws {
    let scene = Scene(), camera = PerspectiveCamera(), parent = Group()
    parent.position = [3, 0, 2]
    let bulb = PointLight(color: [1, 0.5, 0.25], intensity: 2)
    bulb.position.y = 5
    parent.add(bulb)
    scene.add(parent)
    let first = try SceneSnapshot(scene, camera: camera).lighting
    #expect(first.directionalCount == 0)
    let point = try #require(first.points.first)
    #expect(point.position == [3, 5, 2])
    #expect(point.intensity == [2, 1, 0.5])
    #expect(point.decay == 2)
    #expect(point.distance == 0)
    bulb.distance = 10
    bulb.decay = 0
    parent.position.x = 1
    let second = try SceneSnapshot(scene, camera: camera).lighting
    #expect(second.points.first?.position == [1, 5, 2])
    #expect(second.points.first?.distance == 10)
    #expect(second.points.first?.decay == 0)
    #expect(first.points.first?.position == [3, 5, 2])
    parent.visible = false
    #expect(try SceneSnapshot(scene, camera: camera).lighting.points.isEmpty)
}
