import Isomer
import Metal
import Testing
import Three
import ThreeIsomer
import Foundation
import CoreGraphics
import ImageIO

// Keep this signature compiled against the actual adapter and Isomer tag.
private func adapt(_ frame: MetalViewFrame) throws -> RenderTarget {
    try RenderTarget(frame: frame)
}

@Test @MainActor func renderProbe() async throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let queue = try #require(device.makeCommandQueue())
    let probe = try RenderProbe(device: device, format: .rgba8Unorm)
    for (width, height) in [(512, 512), (128, 96)] {
        let target = try RenderTarget.offscreen(queue: queue, width: width, height: height)
        let command = try #require(queue.makeCommandBuffer())
        try probe.encode(into: target, command: command)
        #expect(command.status == .notEnqueued)
        let success = await withCheckedContinuation { continuation in
            command.addCompletedHandler { completed in
                continuation.resume(returning: completed.status == .completed)
            }
            command.commit()
        }
        try #require(success)
        let texture = try #require(target.pass.colorAttachments[0].texture)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: 4 * width,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        func pixel(_ x: Int, _ y: Int) -> [UInt8] {
            let index = (x + y * width) * 4
            return Array(bytes[index..<(index + 4)])
        }
        #expect(pixel(0, 0) == [0, 0, 255, 255])
        #expect(pixel(width / 2, height / 2) == [55, 0, 0, 255])
        #expect(pixel(width * 2 / 3, height / 2) == [0, 255, 0, 255])
        #expect(target.pass.depthAttachment.texture?.width == width)
        #expect(target.pass.depthAttachment.texture?.height == height)
        if width == 512, let path = ProcessInfo.processInfo.environment["THREE_CAPTURE"] {
            let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
            let image = try #require(CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            let destination = try #require(CGImageDestinationCreateWithURL(
                URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            try #require(CGImageDestinationFinalize(destination))
        }
    }
}
