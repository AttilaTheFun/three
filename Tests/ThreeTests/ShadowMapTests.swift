import Metal
import Testing
import Three

@Test @MainActor func movingOffscreenShadow() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let target = try RenderTarget.offscreen(queue: queue, width: 256, height: 256)
    let camera = OrthographicCamera()
    camera.position.z = 6
    let scene = Scene()
    let wall = Mesh(geometry: BoxGeometry(2, 2, 0.1), material: MeshLambertMaterial())
    wall.position.z = -0.05
    wall.receiveShadow = true
    scene.add(wall)
    let caster = Mesh(geometry: BoxGeometry(0.4, 0.4, 0.4), material: MeshBasicMaterial())
    caster.position = [1.5, 0.35, 1.5]
    caster.castShadow = true
    scene.add(caster)
    scene.add(AmbientLight(intensity: .pi / 4))
    let rim = DirectionalLight(intensity: .pi / 4)
    rim.position = [0, 0, 1]
    scene.add(rim)
    let light = DirectionalLight(intensity: .pi)
    light.position = [4, 0, 4]
    light.castShadow = true
    scene.add(light)
    let output = try #require(target.pass.colorAttachments[0].texture)

    func render() async throws {
        let command = try #require(queue.makeCommandBuffer())
        try renderer.encode(scene, camera: camera, into: target, commandBuffer: command)
        let completed = await withCheckedContinuation { result in
            command.addCompletedHandler { result.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(completed)
    }
    func red(_ y: Int) -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes {
            output.getBytes($0.baseAddress!, bytesPerRow: 4,
                            from: MTLRegionMake2D(128, y, 1, 1), mipmapLevel: 0)
        }
        return pixel[0]
    }

    // In shadow the other light and ambient contribute 0.5 linear (188 sRGB).
    try await render()
    #expect(renderer.drawCount == 2)
    #expect((187...189).contains(red(83)) && red(173) == 255)
    caster.position.y = -0.35
    try await render()
    #expect(red(83) == 255 && (187...189).contains(red(173)))
    light.shadow.bias = -0.02
    try await render()
    #expect(red(173) == 255)
    light.shadow.bias = 0
    wall.receiveShadow = false
    try await render()
    #expect(renderer.drawCount == 1 && red(173) == 255)

    // A double-sided receiver seen from behind must light its visible side.
    // A single-sided plane casts from its opposite side until overridden.
    func plane(_ radius: Float) throws -> Geometry {
        let vertices = [Vertex([-radius, -radius, 0]), Vertex([radius, -radius, 0]),
                        Vertex([radius, radius, 0]), Vertex([-radius, radius, 0])]
        return Geometry(try GeometryData(vertices: vertices, indices: [0, 1, 2, 0, 2, 3]))
    }
    wall.receiveShadow = true
    wall.geometry = try plane(1)
    wall.material.side = .double
    wall.position.z = 0
    wall.rotation.y = .pi
    caster.geometry = try plane(0.2)
    try await render()
    #expect(red(83) == 255 && red(173) == 255)
    caster.material.shadowSide = .front
    try await render()
    #expect(red(83) == 255 && (187...189).contains(red(173)))
    wall.castShadow = true
    light.shadow.normalBias = 0.05
    try await render()
    #expect(red(83) == 255 && (187...189).contains(red(173)))
}
