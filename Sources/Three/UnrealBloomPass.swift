import Metal

/// A linear HDR luminosity filter followed by five pairs of separable Gaussian
/// blurs. Composite in linear space and apply the output transfer only once.
/// Use one pass per command queue. The pass reuses its intermediate textures.
@MainActor
public final class UnrealBloomPass {
    /// Optional budget for the linear input and blur pyramid. Use
    /// resolution(width:height:) to allocate scene textures within the same
    /// budget. The final composite still fills the destination. A nil limit
    /// preserves the original input resolution.
    public var maximumPixelCount: Int?

    public func resolution(width: Int, height: Int) throws -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { throw RenderError.invalidTarget("Empty bloom extent") }
        guard let limit = maximumPixelCount else { return (width, height) }
        guard limit > 0 else { throw RenderError.invalidTarget("Expected a positive bloom pixel limit") }
        guard width > limit / height else { return (width, height) }
        let scale = (Double(limit) / (Double(width) * Double(height))).squareRoot()
        let w = min(limit, max(1, Int(Double(width) * scale)))
        return (w, min(limit / w, max(1, Int(Double(height) * scale))))
    }

    public var threshold: Float
    public var strength: Float
    public var radius: Float
    public var toneMapping: ToneMapping = .none
    public var toneMappingExposure: Float = 1
    public private(set) var drawCount = 0

    nonisolated static let radii = [6, 10, 14, 18, 22]
    private let queue: any MTLCommandQueue
    private let library: any MTLLibrary
    private let sampler: any MTLSamplerState
    private let bright, composite: any MTLRenderPipelineState
    private let blur: [any MTLRenderPipelineState]
    private var horizontal = [any MTLTexture]()
    private var vertical = [any MTLTexture]()
    private var highlights: (any MTLTexture)?
    private struct OutputKey: Hashable {
        let color, depth: MTLPixelFormat
        let samples: Int
    }
    private var outputs = [OutputKey: any MTLRenderPipelineState]()

    public init(queue: any MTLCommandQueue, strength: Float = 1, radius: Float = 0, threshold: Float = 0) throws {
        self.queue = queue
        self.strength = strength
        self.radius = radius
        self.threshold = threshold
        let device = queue.device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        self.library = library
        let descriptor = MTLSamplerDescriptor()
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        guard let sampler = device.makeSamplerState(descriptor: descriptor) else {
            throw RenderError.unsupported("Bloom sampler", device: device.name)
        }
        self.sampler = sampler
        let hdr = OutputKey(color: .rgba16Float, depth: .invalid, samples: 1)
        func pipeline(_ name: String) throws -> any MTLRenderPipelineState {
            try Self.pipeline(device: device, library: library, fragment: name, key: hdr)
        }
        bright = try pipeline("bloomBright")
        composite = try pipeline("bloomComposite")
        blur = try Self.radii.map { try pipeline("blur\($0)") }
    }

    private static func pipeline(device: any MTLDevice, library: any MTLLibrary, fragment: String,
                                 key: OutputKey) throws -> any MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "bloomVertex")
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        descriptor.colorAttachments[0].pixelFormat = key.color
        descriptor.depthAttachmentPixelFormat = key.depth
        descriptor.rasterSampleCount = key.samples
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    private func levels(width: Int, height: Int) throws -> any MTLTexture {
        var w = (width + 1) / 2, h = (height + 1) / 2
        if let highlights, highlights.width == w, highlights.height == h { return highlights }
        func image() throws -> any MTLTexture {
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
                width: w, height: h, mipmapped: false)
            desc.usage = [.renderTarget, .shaderRead]
            desc.storageMode = .private
            guard let texture = queue.device.makeTexture(descriptor: desc) else {
                throw RenderError.unsupported("Bloom RGBA16F", device: queue.device.name)
            }
            return texture
        }
        let highlights = try image()
        var x = [any MTLTexture](), y = [any MTLTexture]()
        for _ in Self.radii {
            x.append(try image())
            y.append(try image())
            w = (w + 1) / 2
            h = (h + 1) / 2
        }
        self.highlights = highlights
        horizontal = x
        vertical = y
        return highlights
    }

    /// Add bloom to a linear input. For selective bloom, pass the isolated
    /// objects as input and the full image as base. In that case mixStrength
    /// scales the isolated image and its glow together, as in the r188 example.
    /// The caller owns presentation and commit.
    public func encode(_ input: any MTLTexture, over base: (any MTLTexture)? = nil, mixStrength: Float = 1,
                       into target: RenderTarget, commandBuffer: any MTLCommandBuffer) throws {
        drawCount = 0
        guard target.queue === queue, commandBuffer.commandQueue === queue,
              let output = target.pass.colorAttachments[0].texture else {
            throw RenderError.invalidTarget("Bloom requires the configured queue and a color attachment")
        }
        for texture in [input, base].compactMap({ $0 }) {
            guard texture.device === queue.device, texture !== output, texture.textureType == .type2D,
                  texture.width == input.width, texture.height == input.height else {
                throw RenderError.invalidTarget("Bloom inputs must be separate, matching 2D textures")
            }
        }
        let key = OutputKey(color: output.pixelFormat, depth: target.pass.depthAttachment.texture?.pixelFormat ?? .invalid,
                            samples: target.samples)
        if outputs[key] == nil {
            outputs[key] = try Self.pipeline(device: queue.device, library: library, fragment: "bloomOutput", key: key)
        }
        guard let final = outputs[key] else { throw RenderError.commandFailed("Bloom output pipeline") }
        let size = try resolution(width: input.width, height: input.height)
        let highlights = try levels(width: size.width, height: size.height)

        func draw(_ pipeline: any MTLRenderPipelineState, _ images: [any MTLTexture],
                  _ params: [SIMD4<Float>], to texture: (any MTLTexture)? = nil) throws {
            let pass: MTLRenderPassDescriptor
            if let texture {
                pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .dontCare
                pass.colorAttachments[0].storeAction = .store
            } else { pass = target.pass }
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
                throw RenderError.commandFailed("Bloom encoder")
            }
            defer { encoder.endEncoding() }
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentSamplerState(sampler, index: 0)
            for (i, image) in images.enumerated() { encoder.setFragmentTexture(image, index: i) }
            params.withUnsafeBytes {
                encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            drawCount += 1
        }
        try draw(bright, [input], [[threshold, 0, 0, 0]], to: highlights)
        var previous = highlights
        for i in blur.indices {
            let x = horizontal[i], y = vertical[i]
            try draw(blur[i], [previous], [[1 / Float(x.width), 0, 0, 0]], to: x)
            try draw(blur[i], [x], [[0, 1 / Float(y.height), 0, 0]], to: y)
            previous = y
        }
        try draw(composite, vertical, [[strength, radius, 0, 0]], to: horizontal[0])
        let manual = key.color == .rgba8Unorm || key.color == .bgra8Unorm
        let settings = SIMD4<Float>(toneMapping.shaderMode, max(0, toneMappingExposure), manual ? 1 : 0, 0)
        let mix = SIMD4<Float>(base == nil ? 0 : mixStrength, base == nil ? 1 : mixStrength, 0, 0)
        try draw(final, [base ?? input, input, horizontal[0]], [settings, mix])
    }
}
