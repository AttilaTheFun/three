import Metal

/// A small shared scene for validating a host before loading assets.
/// The two instances overlap. Red is closer and must survive the green draw.
@MainActor
public final class RenderProbe {
    private let pipeline: any MTLRenderPipelineState
    private let depthState: any MTLDepthStencilState
    private let vertices, indices: any MTLBuffer
    private let sample: any MTLTexture
    private let sampler: any MTLSamplerState
    private var depth: (any MTLTexture)?
    private let format: MTLPixelFormat

    public init(device: any MTLDevice, format: MTLPixelFormat) throws {
        self.format = format
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        let layout = MTLVertexDescriptor()
        layout.attributes[0].format = .float2
        layout.attributes[0].bufferIndex = 0
        layout.layouts[0].stride = MemoryLayout<SIMD2<Float>>.stride
        descriptor.vertexDescriptor = layout
        descriptor.vertexFunction = library.makeFunction(name: "probeVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "probeFragment")
        descriptor.colorAttachments[0].pixelFormat = format
        descriptor.depthAttachmentPixelFormat = .depth32Float
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .lessEqual
        d.isDepthWriteEnabled = true
        let tex = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb, width: 1, height: 1, mipmapped: false)
        tex.usage = .shaderRead
        tex.storageMode = .shared
        // The first 256 bytes are zero. Reading at offset zero collapses the triangle.
        let positions = Array(repeating: Float(0), count: 64) + [-0.65, -0.75, 0.65, -0.75, 0, 0.85]
        let order: [UInt16] = [0, 1, 2]
        guard let state = device.makeDepthStencilState(descriptor: d),
              let vb = positions.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: []) }),
              let ib = order.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: []) }),
              let texture = device.makeTexture(descriptor: tex),
              let sampler = device.makeSamplerState(descriptor: MTLSamplerDescriptor()) else {
            throw RenderError.unsupported("Depth, indexed buffers or sRGB texture", device: device.name)
        }
        let pixel: [UInt8] = [128, 255, 255, 255]
        pixel.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: 4)
        }
        self.sampler = sampler
        vertices = vb
        indices = ib
        sample = texture
        depthState = state
    }

    public func encode(into target: RenderTarget, command: any MTLCommandBuffer) throws {
        guard target.device === pipeline.device, target.samples == 1,
              target.pass.colorAttachments[0].texture?.pixelFormat == format else {
            throw RenderError.invalidTarget("Probe pipeline does not match target")
        }
        try target.prepareDepth(reusing: &depth)
        target.pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 1, alpha: 1)
        let pass = try RenderPass(command, target: target)
        pass.encoder.setRenderPipelineState(pipeline)
        pass.encoder.setDepthStencilState(depthState)
        pass.encoder.setVertexBuffer(vertices, offset: 256, index: 0)
        pass.encoder.setFragmentTexture(sample, index: 0)
        pass.encoder.setFragmentSamplerState(sampler, index: 0)
        pass.encoder.drawIndexedPrimitives(type: .triangle, indexCount: 3, indexType: .uint16,
            indexBuffer: indices, indexBufferOffset: 0, instanceCount: 2)
        pass.finish()
    }

    public func render(into target: RenderTarget) throws {
        guard let command = target.queue.makeCommandBuffer() else {
            throw RenderError.commandFailed("Probe command buffer")
        }
        try encode(into: target, command: command)
        if let drawable = target.drawable { command.present(drawable) }
        command.commit()
    }

    public static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct ProbeVertex {
        float4 position [[position]];
        float4 color;
    };

    struct ProbeInput {
        float2 position [[attribute(0)]];
    };

    vertex ProbeVertex probeVertex(ProbeInput input [[stage_in]], uint instance [[instance_id]]) {
        ProbeVertex output;
        float i = float(instance);
        float2 offset = float2(i * 0.4 - 0.2, 0.0);
        output.position = float4(input.position + offset, 0.25 + 0.5 * i, 1.0);
        output.color = float4(1.0 - i, i, 0.0, 1.0);
        return output;
    }

    fragment float4 probeFragment(ProbeVertex input [[stage_in]],
                                   texture2d<float> image [[texture(0)]], sampler s [[sampler(0)]]) {
        return image.sample(s, float2(0.5, 0.5)) * input.color;
    }
    """
}
