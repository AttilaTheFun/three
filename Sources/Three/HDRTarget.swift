import Metal

extension RenderTarget {
    /// An offscreen linear RGBA16Float surface for successive render passes.
    /// With four samples, the resolved surface remains sampleable as a texture.
    public static func hdr(queue: any MTLCommandQueue, width: Int, height: Int, samples: Int = 1) throws -> Self {
        guard width > 0, height > 0, samples == 1 || samples == 4 else {
            throw RenderError.invalidTarget("Expected a positive HDR extent and one or four samples")
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width,
                                                                 height: height, mipmapped: false)
        descriptor.storageMode = .private
        descriptor.usage = [.shaderRead, .renderTarget]
        guard let image = queue.device.makeTexture(descriptor: descriptor) else {
            throw RenderError.unsupported("HDR color attachment", device: queue.device.name)
        }
        let pass = MTLRenderPassDescriptor()
        let color = pass.colorAttachments[0]!
        color.loadAction = .clear
        color.clearColor = MTLClearColorMake(0, 0, 0, 1)
        if samples == 1 {
            color.texture = image
            color.storeAction = .store
        } else {
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = samples
            descriptor.usage = .renderTarget
            guard queue.device.supportsTextureSampleCount(samples),
                  let multisample = queue.device.makeTexture(descriptor: descriptor) else {
                throw RenderError.unsupported("Multisample HDR color attachment", device: queue.device.name)
            }
            color.texture = multisample
            color.resolveTexture = image
            color.storeAction = .multisampleResolve
        }
        return try Self(queue: queue, pass: pass)
    }

    /// The texture that receives the stored color, resolving multisampling when present.
    public var colorTexture: (any MTLTexture)? {
        let attachment = pass.colorAttachments[0]!
        return samples == 1 ? attachment.texture : attachment.resolveTexture
    }
}
