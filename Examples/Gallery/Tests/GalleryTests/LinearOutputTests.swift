import Metal
import Testing
import Three
@testable import Gallery

/// Linear intensity 0.5 converts to 188 in sRGB, compared to 128 with
/// no conversion or 223 if the transfer is applied twice.
@Test @MainActor func outputTransferAndResize() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let output = try LinearOutput(device: device, format: .rgba8Unorm)
    for (width, height) in [(64, 32), (31, 47)] {
        let target = try RenderTarget.offscreen(queue: queue, width: width, height: height)
        let command = try #require(queue.makeCommandBuffer())
        try output.render(into: target, command: command) { linear in
            #expect(linear.width == width && linear.height == height)
            #expect(linear.pass.colorAttachments[0].texture?.pixelFormat == .rgba16Float)
            linear.pass.colorAttachments[0].clearColor = MTLClearColorMake(0.5, 0.25, 0, 1)
            let encoder = try #require(command.makeRenderCommandEncoder(descriptor: linear.pass))
            encoder.endEncoding()
        }
        let completed = await withCheckedContinuation { done in
            command.addCompletedHandler { done.resume(returning: $0.status == .completed) }
            command.commit()
        }
        try #require(completed)
        let image = try #require(target.pass.colorAttachments[0].texture)
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes {
            image.getBytes($0.baseAddress!, bytesPerRow: 4,
                           from: MTLRegionMake2D(width - 1, height - 1, 1, 1), mipmapLevel: 0)
        }
        #expect(pixel == [188, 137, 0, 255])
    }
}
