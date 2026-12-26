import Metal
import Testing
import Three

// Compiled example from the programming contract. Changes to the gallery's
// reference camera must not silently change the library's public API.
@MainActor
private final class CubeDemo {
    let scene = Scene()
    let camera = PerspectiveCamera(fov: 60, aspect: 1, near: 0.1, far: 100)
    let cube: Mesh

    init(texture: Texture) {
        cube = Mesh(geometry: BoxGeometry(1, 1, 1), material: MeshBasicMaterial(map: texture))
        camera.position.z = 3
        scene.add(cube)
    }

    func draw(time: Double, target: RenderTarget, renderer: Renderer) throws {
        guard target.width > 0, target.height > 0 else { return }
        camera.aspect = Float(target.width) / Float(target.height)
        cube.rotation.y = Float(time) * 0.7
        try renderer.render(scene, camera: camera, into: target)
    }
}

@Test @MainActor func texturedMeshAndCache() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let texture = try Texture.image(width: 2, height: 2, rgba: [
        255, 0, 0, 255, 0, 255, 0, 255,
        0, 0, 255, 255, 255, 255, 255, 255,
    ])
    let demo = CubeDemo(texture: texture)
    let renderer = try Renderer(device: device)
    for width in [256, 384] {
        let target = try RenderTarget.offscreen(queue: queue, width: width, height: 256)
        demo.camera.aspect = Float(width) / 256
        let command = try #require(queue.makeCommandBuffer())
        try renderer.encode(demo.scene, camera: demo.camera, into: target, commandBuffer: command)
        #expect(command.status == .notEnqueued)
        let success = await withCheckedContinuation { result in
            command.addCompletedHandler { result.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(success)
        #expect(renderer.pipelineCount == 1)
        #expect(renderer.drawCount == 1)
        #expect(renderer.uploadedBytes == (width == 256 ? 24 * 40 + 36 * 4 + 16 : 0))
        let output = try #require(target.pass.colorAttachments[0].texture)
        func sample(_ x: Int, _ y: Int) -> [UInt8] {
            var pixel = [UInt8](repeating: 0, count: 4)
            pixel.withUnsafeMutableBytes {
                output.getBytes($0.baseAddress!, bytesPerRow: 4,
                    from: MTLRegionMake2D(width / 2 + x, 128 + y, 1, 1), mipmapLevel: 0)
            }
            return pixel
        }
        #expect(sample(-32, -32) == [255, 0, 0, 255])
        #expect(sample(32, -32) == [0, 255, 0, 255])
        #expect(sample(-32, 32) == [0, 0, 255, 255])
        #expect(sample(32, 32) == [255, 255, 255, 255])
    }
}
