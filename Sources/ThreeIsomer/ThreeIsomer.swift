import Isomer
import Three

extension RenderTarget {
    public init(frame: MetalViewFrame) throws {
        try self.init(queue: frame.commandQueue, pass: frame.currentRenderPassDescriptor,
                      drawable: frame.currentDrawable)
        guard device === frame.device, pass.colorAttachments[0].texture === frame.texture else {
            throw RenderError.invalidTarget("MetalView frame and render pass disagree")
        }
    }
}
