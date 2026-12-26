import Metal
import Testing
import Three

@Test @MainActor func filmicExposure() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let target = try RenderTarget.offscreen(queue: queue, width: 32, height: 32)
    let camera = OrthographicCamera()
    camera.position.z = 2
    let scene = Scene()
    scene.add(Mesh(geometry: BoxGeometry(), material: MeshBasicMaterial(color: [0.4, 0.4, 0.4])))

    func sample(_ exposure: Float) async throws -> UInt8 {
        renderer.toneMappingExposure = exposure
        let command = try #require(queue.makeCommandBuffer())
        try renderer.encode(scene, camera: camera, into: target, commandBuffer: command)
        let completed = await withCheckedContinuation { result in
            command.addCompletedHandler { result.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(completed)
        let output = try #require(target.pass.colorAttachments[0].texture)
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes {
            output.getBytes($0.baseAddress!, bytesPerRow: 4,
                            from: MTLRegionMake2D(16, 16, 1, 1), mipmapLevel: 0)
        }
        return pixel[0]
    }

    let plain = try await sample(0)
    #expect(plain == 170)
    renderer.toneMapping = .acesFilmic
    let black = try await sample(0)
    let medium = try await sample(1)
    let bright = try await sample(2)
    #expect(black == 0 && black < medium && medium < bright)

    renderer.toneMapping = .neutral
    let low = try await sample(0.1)
    let gray = try await sample(1)
    let highlight = try await sample(4)
    // For gray input, r188 PBR Neutral maps linear 0.04 to 0.01,
    // 0.4 to 0.36, and 1.6 to ~0.9446 before the sRGB transfer.
    #expect(abs(Int(low) - 25) <= 1)
    #expect(abs(Int(gray) - 162) <= 1)
    #expect(abs(Int(highlight) - 249) <= 1)
}
