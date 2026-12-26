import Metal
import ThreeCore

/// One single-sample depth attachment per in-flight frame. Receiver
/// pipelines sample it after the caster encoder ends on the same command.
@MainActor final class ShadowPass {
    let receiver: any MTLFunction
    private let pipeline: any MTLRenderPipelineState
    private let depthState: any MTLDepthStencilState

    init(device: any MTLDevice) throws {
        let library = try device.makeLibrary(source: Renderer.shadowShader, options: nil)
        guard let fragment = library.makeFunction(name: "shadowLambertFragment") else {
            throw RenderError.unsupported("Shadow receiver", device: device.name)
        }
        receiver = fragment
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexDescriptor = Renderer.vertexDescriptor(instances: true)
        descriptor.vertexFunction = library.makeFunction(name: "shadowVertex")
        descriptor.depthAttachmentPixelFormat = .depth32Float
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let depth = MTLDepthStencilDescriptor()
        depth.isDepthWriteEnabled = true
        depth.depthCompareFunction = .lessEqual
        guard let state = device.makeDepthStencilState(descriptor: depth) else {
            throw RenderError.unsupported("Shadow depth testing", device: device.name)
        }
        depthState = state
    }

    func begin(_ command: any MTLCommandBuffer, size: Int, map: inout (any MTLTexture)?) throws
        -> any MTLRenderCommandEncoder {
        if map?.width != size {
            let texture = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .depth32Float, width: size, height: size, mipmapped: false)
            texture.storageMode = .private
            texture.usage = [.renderTarget, .shaderRead]
            map = command.device.makeTexture(descriptor: texture)
        }
        guard let map else {
            throw RenderError.unsupported("Shadow map allocation", device: command.device.name)
        }
        let pass = MTLRenderPassDescriptor()
        pass.depthAttachment.texture = map
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            throw RenderError.commandFailed("Cannot begin shadow map")
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depthState)
        return encoder
    }
}
