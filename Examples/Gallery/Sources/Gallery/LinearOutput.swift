import Metal
import Three

/// Accumulate light in linear space before applying the display transfer once.
/// The same texture can be reused across frames submitted to the gallery queue.
@MainActor
final class LinearOutput {
    private let pipeline: any MTLRenderPipelineState
    private let sampler: any MTLSamplerState
    private var texture: (any MTLTexture)?

    init(device: any MTLDevice, format: MTLPixelFormat) throws {
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "fullscreenVertex")
        // sRGB attachments perform conversion when the render pass stores.
        let manual = format == .rgba8Unorm || format == .bgra8Unorm
        descriptor.fragmentFunction = library.makeFunction(name: manual ? "displayFragment" : "linearFragment")
        descriptor.colorAttachments[0].pixelFormat = format
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        guard let sampler = device.makeSamplerState(descriptor: MTLSamplerDescriptor()) else {
            throw RenderError.unsupported("Display sampler", device: device.name)
        }
        self.sampler = sampler
    }

    func render(into target: RenderTarget, command: any MTLCommandBuffer,
                draw: (RenderTarget) throws -> Void) throws {
        if texture?.width != target.width || texture?.height != target.height {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float, width: target.width, height: target.height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            texture = target.device.makeTexture(descriptor: descriptor)
        }
        guard let texture else {
            throw RenderError.unsupported("Linear RGBA16F target", device: target.device.name)
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        try draw(RenderTarget(queue: target.queue, pass: pass))

        guard let encoder = command.makeRenderCommandEncoder(descriptor: target.pass) else {
            throw RenderError.commandFailed("Display pass")
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct ScreenVertex { float4 position [[position]]; float2 uv; };

    vertex ScreenVertex fullscreenVertex(uint id [[vertex_id]]) {
        ScreenVertex output;
        float2 uv = float2(float((id << 1u) & 2u), float(id & 2u));
        output.position = float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0);
        output.uv = uv;
        return output;
    }

    float encodeChannel(float value) {
        if (value <= 0.0031308) { return value * 12.92; }
        return 1.055 * pow(value, 0.416666667) - 0.055;
    }

    fragment float4 displayFragment(ScreenVertex input [[stage_in]],
                                     texture2d<float> image [[texture(0)]], sampler s [[sampler(0)]]) {
        float4 color = image.sample(s, input.uv);
        return float4(encodeChannel(color.r), encodeChannel(color.g), encodeChannel(color.b), 1.0);
    }

    fragment float4 linearFragment(ScreenVertex input [[stage_in]],
                                    texture2d<float> image [[texture(0)]], sampler s [[sampler(0)]]) {
        return image.sample(s, input.uv);
    }
    """
}
