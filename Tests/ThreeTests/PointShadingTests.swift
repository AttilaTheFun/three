import Metal
import Testing
import Three

@Test @MainActor func pointLightAttenuation() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let output = try RenderTarget.offscreen(queue: queue, width: 33, height: 33)
    let texture = try #require(output.pass.colorAttachments[0].texture)
    let scene = Scene(), camera = OrthographicCamera()
    camera.position.z = 4
    let box = Mesh(geometry: BoxGeometry(), material: MeshLambertMaterial())
    let lamp = PointLight()
    scene.add(box)
    scene.add(lamp)

    func red(_ z: Float) async throws -> Int {
        lamp.position.z = z
        let command = try #require(queue.makeCommandBuffer())
        try renderer.encode(scene, camera: camera, into: output, commandBuffer: command)
        let completed = await withCheckedContinuation { result in
            command.addCompletedHandler { result.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(completed)
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: 4,
                             from: MTLRegionMake2D(16, 16, 1, 1), mipmapLevel: 0)
        }
        return Int(pixel[0])
    }

    // The center of the front face is at z = 0.5. For unit intensity the
    // linear Lambert values are 1/pi and 1/(4*pi) at distances one and two.
    let near = try await red(1.5)
    let far = try await red(2.5)
    #expect(abs(near - 153) <= 1)
    #expect(abs(far - 80) <= 1)

    // Changing the material in place must switch between the opaque
    // Lambert pipeline and the one that performs the alpha test.
    box.material.alphaMode = .mask(cutoff: 0.5)
    box.material.opacity = 0.25
    let discarded = try await red(1.5)
    #expect(discarded == 0)
    box.material.opacity = 1
    let masked = try await red(1.5)
    #expect(abs(masked - near) <= 1)
    box.material.alphaMode = .opaque
    let opaque = try await red(1.5)
    #expect(opaque == near)

    lamp.decay = 0
    let steady = try await red(2.5)
    #expect(steady == near)
    lamp.distance = 2
    let outside = try await red(2.5)
    #expect(outside == 0)
    lamp.distance = 0
    let physical = MeshStandardMaterial()
    box.material = physical
    let lit = try await red(1.5)
    #expect((145...157).contains(lit))
    lamp.visible = false
    let dark = try await red(1.5)
    #expect(dark == 0)

    // A white conductor has no diffuse lobe. With only an ambient source,
    // its specular response to pi/4 irradiance must be 0.25 linear.
    physical.metalness = 1
    scene.add(AmbientLight(intensity: .pi / 4))
    let reflected = try await red(1.5)
    #expect(abs(reflected - 137) <= 1)
}
