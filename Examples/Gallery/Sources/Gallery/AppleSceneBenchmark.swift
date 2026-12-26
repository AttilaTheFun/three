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
        let allocatedMetalBytes: Int?
        let serializedFramesPerSecond: Double
        let cpuThroughSubmit: Distribution?
        let gpu: Distribution?
        let throughCompletion: Distribution?
        let samples: [Sample]
    }

    static func benchmarkScene(at directory: String, queue: any MTLCommandQueue,
                               demo: String, count: Int?, packed: Bool) async throws {
        let width = 800, height = 600
        let target = try RenderTarget.offscreen(queue: queue, width: width, height: height)
        let terrain = demo == "terrain" ? try TerrainDemo() : nil
        let renderer = terrain != nil ? try Renderer(device: queue.device) : nil
        let particles = try count.map {
            try AttractorsDemo(device: queue.device, format: .rgba8Unorm, count: $0, packed: packed)
        }
        guard terrain != nil || particles != nil else {
            throw RenderError.invalidTarget("Select terrain or attractors for the scene benchmark")
        }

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
                    } else if let renderer, let terrain {
                        renderer.onFrameComplete = completed
                        terrain.prepare(target)
                        guard try renderer.render(terrain.scene, camera: terrain.camera, into: target) else {
                            throw RenderError.commandFailed("Dropped benchmark frame")
                        }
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
                                   completedMS: completedMS, draws: renderer?.drawCount ?? 2,
                                   dispatches: particles == nil ? 0 : 1))
        }

        let elapsed = clock.systemUptime - measurementStart
        // The iOS Simulator can report zero even with live textures and buffers.
        let allocated = queue.device.currentAllocatedSize
        let result = Measurements(device: queue.device.name, demo: demo, count: count ?? 130050,
                                  width: width, height: height, warmup: warmup,
                                  packed: particles == nil ? nil : packed,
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
