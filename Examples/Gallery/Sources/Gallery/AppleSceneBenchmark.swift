#if canImport(ImageIO) && canImport(Darwin)
import Foundation
import Metal
import Three

/// Render the same physical resolution as GalleryBench.mjs. Wait for each
/// completion so a drawable or a busy frame pool cannot drop any simulation
/// steps. This measures serialized offscreen throughput, not display refresh.
@MainActor
extension AppleCapture {
    private struct Sample: Encodable {
        let submitMS: Double
        let gpuMS: Double?
        let completedMS: Double
        let draws: Int
        let dispatches: Int
    }

    private struct Distribution: Encodable {
        let medianMS: Double
        let p95MS: Double

        init?(_ values: [Double], expected: Int) {
            guard !values.isEmpty, values.count == expected else { return nil }
            let ordered = values.sorted()
            medianMS = ordered[(ordered.count - 1) / 2]
            p95MS = ordered[(95 * ordered.count - 1) / 100]
        }
    }

    private struct Measurements: Encodable {
        let device: String
        let demo: String
        let count: Int
        let width: Int
        let height: Int
        let warmup: Int
        let packed: Bool?
        let shadows: Bool?
        let allocatedMetalBytes: Int?
        let serializedFramesPerSecond: Double
        let cpuThroughSubmit: Distribution?
        let gpu: Distribution?
        let throughCompletion: Distribution?
        let samples: [Sample]
    }

    /// Build the workload once. Only pose updates and submissions belong in
    /// the timed loop. A fixed clock keeps successive runs on the same poses.
    private struct Workload {
        let count: Int
        let submit: @MainActor (Double) throws -> Int
    }

    private static func makeWorkload(_ demo: String, settings: Settings, renderer: Renderer,
                                     target: RenderTarget) async throws -> Workload {
        func submitted(_ accepted: Bool, draws: Int? = nil) throws -> Int {
            guard accepted else { throw RenderError.commandFailed("Dropped benchmark frame") }
            return draws ?? renderer.drawCount
        }
        switch demo {
        case "terrain":
            let terrain = try TerrainDemo()
            return Workload(count: 130050) { _ in
                terrain.prepare(target)
                return try submitted(renderer.render(terrain.scene, camera: terrain.camera, into: target))
            }
        case "fox":
            let fox = try await FoxDemo(page: nil, shadows: settings.shadows)
            return Workload(count: 3) { time in
                try fox.update(time: time, target: target)
                return try submitted(renderer.render(fox.scene, camera: fox.camera, into: target))
            }
        case "environment":
            let room = try await EnvironmentDemo(page: nil)
            return Workload(count: 6000) { time in
                try room.update(time: time, target: target, renderer: renderer)
                return try submitted(renderer.render(room.scene, camera: room.camera, into: target))
            }
        case "bloom":
            let bloom = try await BloomDemo(page: nil)
            return Workload(count: 50) { _ in
                let ok = try bloom.render(into: target, renderer: renderer, compact: false, continuous: true)
                return try submitted(ok, draws: bloom.draws)
            }
        case "marching":
            let surface = try await MarchingDemo(page: nil)
            return Workload(count: Int(surface.settings.balls)) { time in
                try surface.update(time: time, fixed: true, target: target, renderer: renderer)
                return try submitted(renderer.render(surface.scene, camera: surface.camera, into: target))
            }
        case "scatter":
            let flowers = try await ScatterDemo(page: nil)
            if let count = settings.count { flowers.count = count }
            return Workload(count: flowers.count) { time in
                let output = try flowers.prepare(time: time, fixed: true, target: target)
                return try submitted(renderer.render(flowers.scene, camera: flowers.camera, into: output))
            }
        case "tokyo", "glb":
            let model = try await ModelDemo(page: nil, tokyo: demo == "tokyo")
            return Workload(count: 1) { time in
                try submitted(model.draw(time: time, target: target, renderer: renderer, interactive: false))
            }
        case "instances":
            let instances = try InstancesDemo(count: settings.count ?? 10000)
            return Workload(count: instances.mesh.count) { time in
                try submitted(instances.draw(time: time, target: target, renderer: renderer))
            }
        case "lighting":
            let lighting = try LightingDemo()
            return Workload(count: 4) { _ in
                try submitted(renderer.render(lighting.scene, camera: lighting.camera, into: target))
            }
        case "cube":
            let cube = try CubeDemo(texture: CubeDemo.crate())
            return Workload(count: 1) { time in
                try submitted(cube.draw(time: time, target: target, renderer: renderer))
            }
        default:
            throw RenderError.invalidTarget("Unsupported benchmark scene: " + demo)
        }
    }

    static func benchmarkScene(at directory: String, queue: any MTLCommandQueue,
                               demo: String, settings: Settings) async throws {
        let width = 800, height = 600
        let target = try RenderTarget.offscreen(queue: queue, width: width, height: height)
        let particles = try settings.particles(for: demo, queue: queue)
        let renderer = particles == nil ? try Renderer(device: queue.device) : nil
        let workload: Workload?
        if let renderer { workload = try await makeWorkload(demo, settings: settings, renderer: renderer, target: target) }
        else { workload = nil }
        var draws = 0

        let warmup = 60, samples = 180
        var readings = [Sample]()
        readings.reserveCapacity(samples)
        let clock = ProcessInfo.processInfo
        var measurementStart = 0.0
        for frame in 0..<(warmup + samples) {
            var submitMS = 0.0
            let start = clock.systemUptime
            if frame == warmup { measurementStart = start }
            let gpu: Double? = try await withCheckedThrowingContinuation { continuation in
                let completed: @MainActor @Sendable (Result<Double?, RenderError>) -> Void = { result in
                    continuation.resume(with: result.mapError { $0 as Error })
                }
                do {
                    if let particles {
                        particles.onFrameComplete = completed
                        try particles.draw(target)
                        draws = 2
                    } else if let renderer, let workload {
                        renderer.onFrameComplete = completed
                        draws = try workload.submit(Double(frame) / 60)
                    } else {
                        throw RenderError.commandFailed("Missing scene")
                    }
                    submitMS = (clock.systemUptime - start) * 1000
                } catch { continuation.resume(throwing: error) }
            }
            let completedMS = (clock.systemUptime - start) * 1000
            guard frame >= warmup else { continue }
            // The particle encoder draws sprites once, then converts to
            // display color. The initialization dispatch only runs at startup.
            readings.append(Sample(submitMS: submitMS, gpuMS: gpu.map { $0 * 1000 },
                                   completedMS: completedMS, draws: draws,
                                   dispatches: particles == nil ? 0 : 1))
        }

        let elapsed = clock.systemUptime - measurementStart
        // The iOS Simulator can report zero even with live textures and buffers.
        let allocated = queue.device.currentAllocatedSize
        let result = Measurements(device: queue.device.name, demo: demo, count: particles?.count ?? workload?.count ?? 0,
                                  width: width, height: height, warmup: warmup,
                                  packed: particles == nil ? nil : settings.packed,
                                  shadows: demo == "fox" ? settings.shadows : nil,
                                  allocatedMetalBytes: allocated > 0 ? allocated : nil,
                                  serializedFramesPerSecond: Double(samples) / elapsed,
                                  cpuThroughSubmit: Distribution(readings.map(\.submitMS), expected: samples),
                                  gpu: Distribution(readings.compactMap(\.gpuMS), expected: samples),
                                  throughCompletion: Distribution(readings.map(\.completedMS), expected: samples),
                                  samples: readings)
        let output = try folder(directory).appendingPathComponent(demo + "-benchmark.json")
        try JSONEncoder().encode(result).write(to: output, options: .atomic)
    }
}
#endif
