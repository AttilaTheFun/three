#if canImport(ImageIO) && canImport(Darwin)
import CoreGraphics
import Foundation
import ImageIO
import Metal
import Three

/// Proof captures are offscreen to exclude display scaling and window chrome.
@MainActor
enum AppleCapture {
    static func cube(at directory: String, queue: any MTLCommandQueue) async throws {
        let folder = directory == "Documents"
            ? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            : URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let renderer = try Renderer(device: queue.device)
        let cube = try CubeDemo(texture: CubeDemo.crate())
        for time in [0, 1] {
            let target = try RenderTarget.offscreen(queue: queue, width: 512, height: 512)
            guard let command = queue.makeCommandBuffer(), let texture = target.pass.colorAttachments[0].texture else {
                throw RenderError.commandFailed("Cannot capture cube")
            }
            cube.update(time: Double(time), width: target.width, height: target.height)
            try renderer.encode(cube.scene, camera: cube.camera, into: target, commandBuffer: command)
            let completed = await withCheckedContinuation { result in
                command.addCompletedHandler { result.resume(returning: $0.status == .completed) }
                command.commit()
            }
            guard completed else { throw RenderError.commandFailed("GPU capture failed") }
            try save(texture, to: folder.appendingPathComponent("cube-\(time).png"))
        }
    }

    private static func save(_ texture: any MTLTexture, to url: URL) throws {
        let width = texture.width, height = texture.height
        var data = Data(count: width * height * 4)
        data.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: 4 * width,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        guard let source = CGDataProvider(data: data as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: source, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let output = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { throw RenderError.commandFailed("Could not encode capture") }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw RenderError.commandFailed("Could not write capture") }
    }
}
#endif
