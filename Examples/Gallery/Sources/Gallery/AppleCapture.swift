#if canImport(ImageIO) && canImport(Darwin)
import CoreGraphics
import Foundation
import ImageIO
import Metal
import Three

/// Proof captures are offscreen to exclude display scaling and window chrome.
@MainActor
enum AppleCapture {
    static func benchmark(at directory: String, queue: any MTLCommandQueue) async throws {
        let url = URL(fileURLWithPath: directory).appendingPathComponent("benchmark.txt")
        var report = "\(queue.device.name) • 512×512 RGBA8 • 10 warmup, 60 measured\n"
        for count in [1000, 10000] {
            let renderer = try Renderer(device: queue.device)
            let demo = try InstancesDemo(count: count)
            let target = try RenderTarget.offscreen(queue: queue, width: 512, height: 512)
            var gpu = [Double](), cpu = [Double]()
            for frame in 0..<70 {
                let start = ProcessInfo.processInfo.systemUptime
                try demo.update(time: Double(frame) / 60, width: 512, height: 512)
                let seconds: Double? = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double?, any Error>) in
                    renderer.onFrameComplete = { result in
                        continuation.resume(with: result.mapError { $0 as Error })
                    }
                    do {
                        guard try renderer.render(demo.scene, camera: demo.camera, into: target) else {
                            throw RenderError.commandFailed("Unexpected dropped benchmark frame")
                        }
                        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
                        if frame >= 10 { cpu.append(elapsed) }
                    } catch { continuation.resume(throwing: error) }
                }
                if frame >= 10, let seconds { gpu.append(seconds * 1000) }
            }
            func metrics(_ timings: [Double]) -> String {
                guard timings.count == 60 else { return "unavailable" }
                let sorted = timings.sorted()
                return "median \((sorted[29] + sorted[30]) / 2) ms, p95 \(sorted[56]) ms"
            }
            report += "\(count) CPU \(metrics(cpu)), GPU \(metrics(gpu)), draws \(renderer.drawCount), static uploads \(renderer.uploadedBytes), transient \(renderer.transientBytes), allocations \(renderer.transientAllocations)\n"
        }
        try report.write(to: url, atomically: true, encoding: .utf8)
    }

    static func capture(at directory: String, queue: any MTLCommandQueue, tokyo: Bool) async throws {
        let folder = directory == "Documents"
            ? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            : URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let renderer = try Renderer(device: queue.device)
        let cube = try CubeDemo(texture: CubeDemo.crate())
        let model = tokyo ? try await ModelDemo(page: nil, tokyo: true) : nil
        try model?.prepare(renderer: renderer)
        let prefix = tokyo ? "tokyo" : "cube"
        for time in [0, 1] {
            let target = try RenderTarget.offscreen(queue: queue, width: 512, height: 512)
            guard let command = queue.makeCommandBuffer(), let texture = target.pass.colorAttachments[0].texture else {
                throw RenderError.commandFailed("Cannot capture scene")
            }
            if let model {
                try model.update(time: Double(time), target: target)
                try renderer.encode(model.model.scene, camera: model.camera, into: target, commandBuffer: command)
            } else {
                cube.update(time: Double(time), width: target.width, height: target.height)
                try renderer.encode(cube.scene, camera: cube.camera, into: target, commandBuffer: command)
            }
            let completed = await withCheckedContinuation { result in
                command.addCompletedHandler { result.resume(returning: $0.status == .completed) }
                command.commit()
            }
            guard completed else { throw RenderError.commandFailed("GPU capture failed") }
            try save(texture, to: folder.appendingPathComponent("\(prefix)-\(time).png"))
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
