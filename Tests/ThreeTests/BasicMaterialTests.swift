import Metal
import Testing
import Three

@Test @MainActor func opaqueBasicPipeline() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let target = try RenderTarget.offscreen(queue: queue, width: 32, height: 32)
    target.pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
    let scene = Scene(), camera = OrthographicCamera()
    camera.position.z = 5
    let map = try Texture(width: 1, height: 1, rgba: [128, 255, 255, 0], colorSpace: .sRGB)
    let material = MeshBasicMaterial(color: [1, 0.5, 0], map: map)
    let box = BoxGeometry()
    let mesh = Mesh(geometry: box, material: material)
    scene.add(mesh)

    func sample() async throws -> [UInt8] {
        let command = try #require(queue.makeCommandBuffer())
        try renderer.encode(scene, camera: camera, into: target, commandBuffer: command)
        let completed = await withCheckedContinuation { done in
            command.addCompletedHandler { done.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(completed)
        let image = try #require(target.pass.colorAttachments[0].texture)
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes {
            image.getBytes($0.baseAddress!, bytesPerRow: 4,
                           from: MTLRegionMake2D(16, 16, 1, 1), mipmapLevel: 0)
        }
        return pixel
    }

    // sRGB texels decode before multiplication. The opaque material ignores alpha.
    let front = try await sample()
    #expect(front == [128, 188, 0, 255])
    mesh.scale.x = -1
    material.side = .double
    let mirrored = try await sample()
    #expect(mirrored == front)
    #expect(renderer.pipelineCount == 1)

    material.alphaMode = .mask(cutoff: 0.5)
    let masked = try await sample()
    #expect(masked == [0, 0, 0, 255])
    #expect(renderer.pipelineCount == 2)

    material.alphaMode = .opaque
    renderer.toneMapping = .acesFilmic
    let mapped = try await sample()
    #expect(mapped != front)
    renderer.toneMapping = .none

    scene.remove(mesh)
    let instances = try InstancedMesh(geometry: box, material: material, count: 1)
    try instances.setColorAt(0, [0, 1, 1])
    scene.add(instances)
    let tinted = try await sample()
    #expect(tinted == [0, 188, 0, 255])
    #expect(renderer.pipelineCount == 2)
}
