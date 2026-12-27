#if canImport(ImageIO) && canImport(Darwin)
import CoreGraphics
import Foundation
import Darwin
import ImageIO
import Metal
import Three

/// Proof captures are offscreen to exclude display scaling and window chrome.
@MainActor
enum AppleCapture {
    static func folder(_ path: String) throws -> URL {
        let url = path == "Documents"
            ? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            : URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func firstFrame(at directory: String, launch: Double) throws {
        let elapsed = Date().timeIntervalSince1970 - launch
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        var result = "Launch request through first GPU completion: \(elapsed * 1000) ms\n"
        if status == KERN_SUCCESS {
            result += "Physical footprint \(info.phys_footprint) bytes, resident \(info.resident_size) bytes\n"
        }
        try result.write(to: folder(directory).appendingPathComponent("launch.txt"), atomically: true, encoding: .utf8)
    }

    static func benchmark(at directory: String, queue: any MTLCommandQueue) async throws {
        let url = try folder(directory).appendingPathComponent("benchmark.txt")
        var report = "\(queue.device.name) • 512×512 RGBA8 • 10 warmup, 60 measured\n"
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        func metrics(_ timings: [Double]) -> String {
            guard timings.count == 60 else { return "unavailable" }
            let sorted = timings.sorted()
            return "median \((sorted[29] + sorted[30]) / 2) ms, p95 \(sorted[56]) ms"
        }
        for count in [1000, 10000, 0] {
            let renderer = try Renderer(device: queue.device)
            let tokyo = count == 0 ? try await ModelDemo(page: nil, tokyo: true) : nil
            let instances = count == 0 ? nil : try InstancesDemo(count: count)
            try tokyo?.prepare(renderer: renderer)
            let target = try RenderTarget.offscreen(queue: queue, width: 512, height: 512)
            var gpu = [Double](), cpu = [Double](), updates = [Double](), skins = [Double]()
            for frame in 0..<70 {
                let start = now()
                let time = Double(frame) / 60
                let scene: Scene, camera: Camera
                if let tokyo {
                    try tokyo.update(time: time, target: target)
                    scene = tokyo.model.scene
                    camera = tokyo.camera
                } else if let instances {
                    try instances.update(time: time, width: 512, height: 512)
                    scene = instances.scene
                    camera = instances.camera
                } else { fatalError("Missing benchmark scene") }
                if frame >= 10 { updates.append((now() - start) * 1000) }
                let seconds = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double?, any Error>) in
                    renderer.onFrameComplete = { result in
                        continuation.resume(with: result.mapError { $0 as Error })
                    }
                    do {
                        guard try renderer.render(scene, camera: camera, into: target) else {
                            throw RenderError.commandFailed("Unexpected dropped benchmark frame")
                        }
                        if frame >= 10 { cpu.append((now() - start) * 1000) }
                    } catch { continuation.resume(throwing: error) }
                }
                if frame >= 10, let seconds { gpu.append(seconds * 1000) }
                // Repeat the current pose after GPU retirement. This isolates
                // deformation cost without adding instrumentation to the mixer.
                if let tokyo, frame >= 10 {
                    let start = now()
                    try tokyo.model.updateSkins()
                    skins.append((now() - start) * 1000)
                }
            }
            report += "\(count == 0 ? "Tokyo" : String(count)) CPU \(metrics(cpu)), GPU \(metrics(gpu)), draws \(renderer.drawCount), uploads \(renderer.uploadedBytes), transient \(renderer.transientBytes), allocations \(renderer.transientAllocations)\n"
            report += "Scene update \(metrics(updates))\n"
            if !skins.isEmpty { report += "Skin refresh alone (same pose) \(metrics(skins))\n" }
        }
        try report.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Copy the effective settings from the live scene, after validation.
    struct Settings {
        var count: Int?
        var packed = true
        var shadows = true

        @MainActor
        func particles(for demo: String, queue: any MTLCommandQueue) throws -> AttractorsDemo? {
            guard demo == "attractors" else { return nil }
            return try AttractorsDemo(device: queue.device, format: .rgba8Unorm,
                                      count: count ?? 262144, packed: packed)
        }
    }

    static func capture(at directory: String, queue: any MTLCommandQueue, demo: String,
                        settings: Settings = Settings()) async throws {
        let folder = try folder(directory)
        let renderer = try Renderer(device: queue.device)
        let cube = demo == "cube" ? try CubeDemo(texture: CubeDemo.crate()) : nil
        let instances = demo == "instances" ? try InstancesDemo(count: settings.count ?? 10000) : nil
        let lighting = demo == "lighting" ? try LightingDemo() : nil
        let model = demo == "tokyo" || demo == "glb" ? try await ModelDemo(page: nil, tokyo: demo == "tokyo") : nil
        try model?.prepare(renderer: renderer)
        let fox = demo == "fox" ? try await FoxDemo(page: nil, shadows: settings.shadows) : nil
        let environment = demo == "environment" ? try await EnvironmentDemo(page: nil) : nil
        let marching = demo == "marching" ? try await MarchingDemo(page: nil) : nil
        let scatter = demo == "scatter" ? try await ScatterDemo(page: nil) : nil
        if let scatter, let count = settings.count { scatter.count = count }
        let bloom = demo == "bloom" ? try await BloomDemo(page: nil) : nil
        let terrain = demo == "terrain" ? try TerrainDemo() : nil
        let attractors = try settings.particles(for: demo, queue: queue)
        for time in [0, 1] {
            let target = try RenderTarget.offscreen(queue: queue, width: 512, height: 512)
            guard let command = queue.makeCommandBuffer(), let texture = target.pass.colorAttachments[0].texture else {
                throw RenderError.commandFailed("Cannot capture scene")
            }
            if let model {
                try model.update(time: Double(time), target: target)
                try renderer.encode(model.model.scene, camera: model.camera, into: target, commandBuffer: command)
            } else if let fox {
                try fox.update(time: Double(time), target: target)
                try renderer.encode(fox.scene, camera: fox.camera, into: target, commandBuffer: command)
            } else if let environment {
                try environment.update(time: Double(time), target: target, renderer: renderer)
                try renderer.encode(environment.scene, camera: environment.camera, into: target, commandBuffer: command)
            } else if let marching {
                try marching.update(time: Double(time), fixed: true, target: target, renderer: renderer)
                try renderer.encode(marching.scene, camera: marching.camera, into: target, commandBuffer: command)
            } else if let scatter {
                let output = try scatter.prepare(time: Double(time), fixed: true, target: target)
                try renderer.encode(scatter.scene, camera: scatter.camera, into: output, commandBuffer: command)
            } else if let bloom {
                if time == 1 { bloom.toggle(.zero) }
                try bloom.encode(into: target, renderer: renderer, command: command)
            } else if let terrain {
                // Exercise the nearest of four intersections in the second capture.
                if time == 1 { terrain.pick([0.75, 0.6]) }
                terrain.prepare(target)
                try renderer.encode(terrain.scene, camera: terrain.camera, into: target, commandBuffer: command)
            } else if let attractors {
                // Match the initial displayed step, then advance one simulated second.
                try attractors.encode(into: target, command: command, steps: time == 0 ? 1 : 60)
            } else if let instances {
                try instances.prepare(time: Double(time), target: target)
                try renderer.encode(instances.scene, camera: instances.camera, into: target, commandBuffer: command)
            } else if let lighting {
                try renderer.encode(lighting.scene, camera: lighting.camera, into: target, commandBuffer: command)
            } else if let cube {
                cube.update(time: Double(time), width: target.width, height: target.height)
                try renderer.encode(cube.scene, camera: cube.camera, into: target, commandBuffer: command)
            } else {
                throw RenderError.invalidTarget("Unsupported capture scene: " + demo)
            }
            let completed = await withCheckedContinuation { result in
                command.addCompletedHandler { result.resume(returning: $0.status == .completed) }
                command.commit()
            }
            guard completed else { throw RenderError.commandFailed("GPU capture failed") }
            try save(texture, to: folder.appendingPathComponent("\(demo)-\(time).png"))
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
