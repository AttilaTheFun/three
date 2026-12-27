import Metal
import Testing
import Three

/// Changing from one ordinary mesh to a large instance range on the same
/// pipeline must draw exactly the same objects as the opposite order.
@Test @MainActor func mixedInstanceRanges() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let target = try RenderTarget.offscreen(queue: queue, width: 256, height: 256)
    let output = try #require(target.pass.colorAttachments[0].texture)
    let scene = Scene()
    let camera = OrthographicCamera()
    camera.position.z = 3
    let box = BoxGeometry(2 / 128, 4 / 128, 0.02)
    let white = MeshLambertMaterial()
    let single = Mesh(geometry: box, material: white)
    single.position.x = -0.875
    single.scale = [4, 8, 1]
    let grid = try InstancedMesh(geometry: box, material: white, count: 2048)
    func center(_ index: Int) -> (Int, Int) { (38 + 3 * (index % 64), 34 + 6 * (index / 64)) }
    for i in 0..<grid.count {
        let (x, y) = center(i)
        let p = Vector3((Float(x) + 0.5) / 128 - 1, 1 - (Float(y) + 0.5) / 128, 0)
        try grid.setMatrixAt(i, Matrix4(position: p, quaternion: Quaternion(), scale: [1, 1, 1]))
        try grid.setColorAt(i, i.isMultiple(of: 2) ? [1, 0, 0] : [0, 1, 0])
    }
    scene.add(AmbientLight(intensity: .pi))
    scene.add(single)
    scene.add(grid)

    func render(singleFirst: Bool) async throws -> [UInt8] {
        single.renderOrder = singleFirst ? -1 : 1
        let command = try #require(queue.makeCommandBuffer())
        try renderer.encode(scene, camera: camera, into: target, commandBuffer: command)
        let completed = await withCheckedContinuation { done in
            command.addCompletedHandler { done.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(completed)
        #expect(renderer.drawCount == 2)
        #expect(renderer.pipelineCount == 1)
        var image = [UInt8](repeating: 0, count: 256 * 256 * 4)
        image.withUnsafeMutableBytes {
            output.getBytes($0.baseAddress!, bytesPerRow: 256 * 4, from: MTLRegionMake2D(0, 0, 256, 256), mipmapLevel: 0)
        }
        return image
    }

    let first = try await render(singleFirst: true)
    let last = try await render(singleFirst: false)
    #expect(first.elementsEqual(last))
    func rgb(_ x: Int, _ y: Int) -> SIMD3<UInt8> {
        let i = (256 * y + x) * 4
        return [first[i], first[i+1], first[i+2]]
    }
    #expect(rgb(16, 128) == [255, 255, 255])
    for i in 0..<grid.count {
        let (x, y) = center(i)
        let expected: SIMD3<UInt8> = i.isMultiple(of: 2) ? [255, 0, 0] : [0, 255, 0]
        try #require(rgb(x, y) == expected, "Instance \(i)")
    }
}
