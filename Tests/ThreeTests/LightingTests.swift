import Metal
import Testing
import Three

@Test @MainActor func overlappingTransparency() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let target = try RenderTarget.offscreen(queue: queue, width: 512, height: 512)
    let camera = OrthographicCamera()
    camera.position.z = 6
    let scene = Scene(), group = Group()
    group.scale = [-1, 1, 0.5]
    scene.add(group)
    let box = BoxGeometry()
    let base = Mesh(geometry: box, material: MeshLambertMaterial(color: [0, 1, 0]))
    base.scale = [2, 2, 1]
    group.add(base)
    for _ in 0..<3 {
        let sun = DirectionalLight(intensity: .pi * 0.25)
        sun.position = [0, 0, 1]
        scene.add(sun)
    }
    scene.add(AmbientLight(intensity: .pi * 0.25))
    for z in [3, 1] {
        let material = MeshBasicMaterial(color: z == 3 ? [1, 0, 0] : [0, 0, 1])
        material.alphaMode = .blend
        material.opacity = 128 / 255
        let mesh = Mesh(geometry: box, material: material)
        mesh.position.z = Float(z)
        group.add(mesh)
    }
    let command = try #require(queue.makeCommandBuffer())
    try renderer.encode(scene, camera: camera, into: target, commandBuffer: command)
    let completed = await withCheckedContinuation { result in
        command.addCompletedHandler { result.resume(returning: $0.status == .completed) }
        command.commit()
    }
    try #require(completed)
    #expect(renderer.drawCount == 3)
    #expect(renderer.pipelineCount == 2)
    #expect(renderer.uploadedBytes == 24 * 40 + 36 * 4)
    let output = try #require(target.pass.colorAttachments[0].texture)
    func sample(_ x: Int) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes {
            output.getBytes($0.baseAddress!, bytesPerRow: 4,
                            from: MTLRegionMake2D(x, 256, 1, 1), mipmapLevel: 0)
        }
        return pixel
    }
    #expect(sample(32) == [0, 255, 0, 255])
    let center = sample(256)
    #expect(center == [128, 63, 64, 255])
    scene.add(DirectionalLight())
    let second = try #require(queue.makeCommandBuffer())
    #expect(throws: RenderError.unsupported("More than three directional lights", device: device.name)) {
        try renderer.encode(scene, camera: camera, into: target, commandBuffer: second)
    }
}
