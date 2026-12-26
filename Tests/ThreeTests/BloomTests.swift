import Metal
import Testing
import Three

@Test @MainActor func bloomThresholdAndResize() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let bloom = try UnrealBloomPass(queue: queue, strength: 1, radius: 0.5, threshold: 0.5)

    // The offscreen inputs use linear unorm samples. The output is display encoded.
    func image(_ size: Int, _ level: UInt8) throws -> any MTLTexture {
        let input = try RenderTarget.offscreen(queue: queue, width: size, height: size)
        let texture = try #require(input.pass.colorAttachments[0].texture)
        let bytes = [UInt8](repeating: level, count: size * size * 4)
        bytes.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: size * 4)
        }
        return texture
    }
    func sample(_ size: Int, over level: UInt8? = nil, mix: Float = 1) async throws -> Int {
        let input = try image(size, 51)
        let base = try level.map { try image(size, $0) }
        let target = try RenderTarget.offscreen(queue: queue, width: size, height: size)
        let output = try #require(target.pass.colorAttachments[0].texture)
        let command = try #require(queue.makeCommandBuffer())
        try bloom.encode(input, over: base, mixStrength: mix, into: target, commandBuffer: command)
        #expect(bloom.drawCount == 13)
        let ok = await withCheckedContinuation { done in
            command.addCompletedHandler { result in done.resume(returning: result.status == .completed) }
            command.commit()
        }
        try #require(ok)
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes {
            output.getBytes($0.baseAddress!, bytesPerRow: 4,
                from: MTLRegionMake2D(size/2, size/2, 1, 1), mipmapLevel: 0)
        }
        return Int(pixel[0])
    }
    let dim = try await sample(65)
    #expect(abs(dim - 124) <= 1)
    bloom.threshold = 0
    // The composite uses the r188 multiplier of three before addition.
    bloom.strength = 1 / 3
    let bright = try await sample(65)
    #expect((225...233).contains(bright))
    let resized = try await sample(31)
    #expect(abs(bright - resized) <= 1)
    let baseOnly = try await sample(31, over: 102, mix: 0)
    #expect(abs(baseOnly - 170) <= 1)
    let layered = try await sample(31, over: 102, mix: 0.5)
    #expect(abs(bright - layered) <= 2)
    bloom.toneMapping = .neutral
    bloom.toneMappingExposure = 0
    let black = try await sample(31)
    #expect(black == 0)
}

@Test @MainActor func independentHDRScenePasses() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let renderer = try Renderer(device: device)
    let scene = Scene(), camera = OrthographicCamera()
    camera.position.z = 4
    let paint = MeshBasicMaterial(color: [1, 0, 0])
    scene.add(Mesh(geometry: BoxGeometry(), material: paint))
    let first = try RenderTarget.hdr(queue: queue, width: 32, height: 32)
    let samples = device.supportsTextureSampleCount(4) ? 4 : 1
    let second = try RenderTarget.hdr(queue: queue, width: 32, height: 32, samples: samples)
    let output = try RenderTarget.offscreen(queue: queue, width: 32, height: 32)
    let mix = try UnrealBloomPass(queue: queue, strength: 0)
    let image = try #require(output.colorTexture)
    let (events, completion) = AsyncStream<Bool>.makeStream()
    defer { completion.finish() }
    renderer.onFrameComplete = { result in
        if case .success = result { completion.yield(true) } else { completion.yield(false) }
    }
    var iterator = events.makeAsyncIterator()
    for i in 0..<4 {
        let submitted = try renderer.render(into: output) { command in
            paint.color = [1, 0, 0]
            try renderer.encode(scene, camera: camera, into: first, commandBuffer: command)
            if i > 0 { #expect(renderer.transientAllocations == 0) }
            paint.color = [0, 1, 0]
            try renderer.encode(scene, camera: camera, into: second, commandBuffer: command)
            if i > 0 { #expect(renderer.transientAllocations == 0) }
            try mix.encode(try #require(first.colorTexture), over: second.colorTexture,
                           into: output, commandBuffer: command)
        }
        try #require(submitted)
        let completed = await iterator.next()
        try #require(completed == true)
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes {
            image.getBytes($0.baseAddress!, bytesPerRow: 4,
                           from: MTLRegionMake2D(16, 16, 1, 1), mipmapLevel: 0)
        }
        // Reusing the first pass's uniforms within a frame would yield green.
        #expect(pixel == [255, 255, 0, 255])
    }
}

@Test @MainActor func bloomResolutionBudget() throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let bloom = try UnrealBloomPass(queue: queue)
    let original = try bloom.resolution(width: 1081, height: 1700)
    #expect(original.width == 1081 && original.height == 1700)
    bloom.maximumPixelCount = 480_000
    for (w, h) in [(1081, 1700), (1700, 1081), (800, 600), (320, 180), (1, 1_000_000)] {
        let size = try bloom.resolution(width: w, height: h)
        #expect(size.width > 0 && size.height > 0)
        #expect(size.width <= w && size.height <= h && size.width * size.height <= 480_000)
        if w * h <= 480_000 { #expect(size.width == w && size.height == h) }
        if w > 1 { #expect(abs(size.height * w - size.width * h) <= max(w, h)) }
    }
    bloom.maximumPixelCount = 0
    #expect(throws: RenderError.self) { _ = try bloom.resolution(width: 1, height: 1) }
}
