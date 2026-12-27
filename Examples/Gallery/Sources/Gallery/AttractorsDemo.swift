import Foundation
import Metal
import Three

/// Three.js r188 webgpu_tsl_compute_attractors_particles. The Metal kernels
/// implement the example's TSL nodes. See ThirdParty/Three.js-LICENSE.
@MainActor
final class AttractorsDemo {
    let camera = PerspectiveCamera(fov: 25, near: 0.1, far: 100)
    let count: Int
    // Keep the index buffer small while amortizing the per-instance work of
    // software WebGPU. The final batch clips any unused quads.
    private let batch: Int
    var paused = false
    struct Settings: Equatable {
        var spin = 2.75
        var attractorMassExponent = 7.0
        var particleMassExponent = 4.0
        var maxSpeed = 8.0
        var damping = 0.1
        var extent = 8.0
        var size = 8.0 // Thousandths of a scene unit.

        var dynamics: SIMD4<Float> {
            // Precompute the shared mass factor. The per-particle multiplier
            // stays in positions.w with the same sign as the TSL expression.
            let exponent = Int(attractorMassExponent.rounded() + particleMassExponent.rounded()) - 11
            return [Float(spin), Float(6.67 * pow(10.0, Double(exponent))), Float(maxSpeed), Float(1 - damping)]
        }
    }

    var settings = Settings() {
        didSet { dynamics = settings.dynamics }
    }
    private var dynamics = Settings().dynamics
    var needsReset = true
    private let initialize, advance: any MTLComputePipelineState
    private let output: LinearOutput
    private let particles: any MTLRenderPipelineState
    private let positions, velocities, indices: any MTLBuffer
    private var azimuth = atan2(Float(3), 8)
    private var elevation = atan2(Float(5), Float(73).squareRoot())
    private var radius = Float(98).squareRoot()
    private var drag = SIMD2<Float>.zero
    private var pinch: Float = 1

    init(device: any MTLDevice, format: MTLPixelFormat, count: Int, packed: Bool) throws {
        batch = packed ? min(1024, count) : 1
        self.count = count
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let seed = library.makeFunction(name: "seedParticles"),
              let step = library.makeFunction(name: "stepParticles") else {
            throw RenderError.commandFailed("Particle kernels unavailable")
        }
        initialize = try device.makeComputePipelineState(function: seed)
        advance = try device.makeComputePipelineState(function: step)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "spriteVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "spriteFragment")
        let color = descriptor.colorAttachments[0]!
        output = try LinearOutput(device: device, format: format)
        color.pixelFormat = .rgba16Float
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        color.destinationAlphaBlendFactor = .one
        particles = try device.makeRenderPipelineState(descriptor: descriptor)
        let bytes = count * MemoryLayout<SIMD4<Float>>.stride
        var order = [UInt16]()
        for i in 0..<batch {
            let a = UInt16(4 * i)
            order += [a, a + 1, a + 2, a + 2, a + 1, a + 3]
        }
        guard let p = device.makeBuffer(length: bytes, options: .storageModePrivate),
              let v = device.makeBuffer(length: bytes, options: .storageModePrivate),
              let quad = order.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: []) })
        else { throw RenderError.commandFailed("Particle buffer allocation") }
        positions = p
        velocities = v
        indices = quad
    }

    func orbit(_ offset: SIMD2<Float>, ended: Bool) {
        let delta = (offset - drag) * 0.008
        azimuth -= delta.x
        elevation = min(1.55, max(-1.55, elevation + delta.y))
        drag = ended ? .zero : offset
    }

    func magnify(_ value: Float, ended: Bool) {
        guard value > 0 else { return }
        radius = min(50, max(0.1, radius * pinch / value))
        pinch = ended ? 1 : value
    }

    private func dispatch(_ pipeline: any MTLComputePipelineState, command: any MTLCommandBuffer) throws {
        guard let encoder = command.makeComputeCommandEncoder() else {
            throw RenderError.commandFailed("Particle compute encoder")
        }
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(positions, offset: 0, index: 0)
        encoder.setBuffer(velocities, offset: 0, index: 1)
        if pipeline === advance {
            var parameters = (dynamics, SIMD4<Float>(Float(settings.extent), 0, 0, 0))
            withUnsafeBytes(of: &parameters) { encoder.setBytes($0.baseAddress!, length: $0.count, index: 2) }
        }
        encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
        encoder.endEncoding()
    }

    #if canImport(ImageIO) && canImport(Darwin)
    var onFrameComplete: (@MainActor @Sendable (Result<Double?, RenderError>) -> Void)?
    #endif

    func draw(_ target: RenderTarget) throws {
        guard let command = target.queue.makeCommandBuffer() else {
            throw RenderError.commandFailed("Particle command buffer")
        }
        try encode(into: target, command: command)
        if let drawable = target.drawable { command.present(drawable) }
        #if canImport(ImageIO) && canImport(Darwin)
        if let onFrameComplete {
            command.addCompletedHandler { buffer in
                let duration = buffer.gpuEndTime - buffer.gpuStartTime
                let result: Result<Double?, RenderError> = buffer.status == .completed
                    ? .success(duration > 0 ? duration : nil)
                    : .failure(.commandFailed("Particle command buffer failed on " + buffer.device.name))
                Task { @MainActor in onFrameComplete(result) }
            }
        }
        #endif
        command.commit()
    }

    func encode(into target: RenderTarget, command: any MTLCommandBuffer, steps: Int = 1) throws {
        camera.aspect = Float(target.width) / Float(target.height)
        let horizontal = radius * cos(elevation)
        camera.position = [horizontal * sin(azimuth), radius * sin(elevation), horizontal * cos(azimuth)]
        camera.lookAt(.zero)
        camera.updateMatrixWorld()
        guard let view = camera.matrixWorld.invertedAffine()
        else { throw RenderError.commandFailed("Particle frame") }
        if needsReset { try dispatch(initialize, command: command) }
        if !paused {
            for _ in 0..<steps { try dispatch(advance, command: command) }
        }
        try output.render(into: target, command: command) { linear in
            try drawParticles(into: linear, view: view, command: command)
        }
        needsReset = false
    }

    private func drawParticles(into target: RenderTarget, view: Matrix4, command: any MTLCommandBuffer) throws {
        target.pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        guard let encoder = command.makeRenderCommandEncoder(descriptor: target.pass) else {
            throw RenderError.commandFailed("Particle render encoder")
        }
        encoder.setRenderPipelineState(particles)
        encoder.setVertexBuffer(positions, offset: 0, index: 0)
        encoder.setVertexBuffer(velocities, offset: 0, index: 1)
        let layout = SIMD4<UInt32>(UInt32(count), UInt32(batch), 0, 0)
        let appearance = SIMD4<Float>(Float(settings.size / 1000), Float(settings.maxSpeed), 0, 0)
        var matrices = (view, camera.projectionMatrix, layout, appearance)
        withUnsafeBytes(of: &matrices) { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: 6 * batch, indexType: .uint16,
            indexBuffer: indices, indexBufferOffset: 0, instanceCount: (count + batch - 1) / batch)
        encoder.endEncoding()
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    // Three.js Hash.js, using six fixed offsets instead of Math.random().
    float particleHash(uint seed) {
        uint state = seed * 747796405u + 2891336453u;
        uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
        return float((word >> 22u) ^ word) * (1.0 / 4294967296.0);
    }

    kernel void seedParticles(device float4 *positions [[buffer(0)]],
                              device float4 *velocities [[buffer(1)]],
                              uint i [[thread_position_in_grid]]) {
        float3 samplePoint = float3(particleHash(i + 124153u), particleHash(i + 2159041u), particleHash(i + 4903747u));
        float3 p = (samplePoint - float3(0.5)) * float3(5.0, 0.2, 5.0);
        float phi = particleHash(i + 7197041u) * 6.28318530718;
        float theta = particleHash(i + 9324733u) * 3.14159265359;
        float3 v = float3(sin(phi) * sin(theta), cos(phi), sin(phi) * cos(theta)) * 0.05;
        // TSL remap(0.25, 1) maps that input range to [0,1] without clamping.
        positions[i] = float4(p, (particleHash(i + 13548139u) - 0.25) / 0.75);
        velocities[i] = float4(v, 0.0);
    }

    float3 attraction(float3 offset, float3 axis, float mass, float spin) {
        float r2 = max(dot(offset, offset), 0.00000001);
        float strength = mass / r2;
        return (offset / sqrt(r2) + cross(axis, offset) * spin) * strength;
    }

    struct Parameters { float4 dynamics; float4 volume; };

    kernel void stepParticles(device float4 *positions [[buffer(0)]],
                              device float4 *velocities [[buffer(1)]],
                              constant Parameters &params [[buffer(2)]],
                              uint i [[thread_position_in_grid]]) {
        float4 particle = positions[i];
        float3 p = particle.xyz;
        float spin = params.dynamics.x;
        float mass = params.dynamics.y * particle.w;
        float3 up = float3(0.0, 1.0, 0.0);
        float3 force = attraction(float3(-1.0, 0.0, 0.0) - p, up, mass, spin);
        force += attraction(float3(1.0, 0.0, -0.5) - p, up, mass, spin);
        force += attraction(float3(0.0, 0.5, 1.0) - p, normalize(float3(1.0, 0.0, -0.5)), mass, spin);
        float3 v = velocities[i].xyz + force * (1.0 / 60.0);
        v *= params.dynamics.w * min(1.0, params.dynamics.z / max(length(v), 0.000001));
        p += v * (1.0 / 60.0);
        float extent = params.volume.x;
        p -= floor((p + float3(0.5 * extent)) / extent) * extent;
        positions[i] = float4(p, particle.w);
        velocities[i] = float4(v, 0.0);
    }

    struct CameraMatrices { float4x4 view; float4x4 projection; uint4 layoutInfo; float4 appearance; };
    struct Sprite { float4 position [[position]]; float3 color; };

    vertex Sprite spriteVertex(uint vertexIndex [[vertex_id]], uint batch [[instance_id]],
                               const device float4 *positions [[buffer(0)]],
                               const device float4 *velocities [[buffer(1)]],
                               constant CameraMatrices &camera [[buffer(2)]]) {
        uint corner = vertexIndex & 3u;
        uint i = batch * camera.layoutInfo.y + (vertexIndex >> 2u);
        Sprite sprite;
        if (i >= camera.layoutInfo.x) {
            sprite.position = float4(2.0, 2.0, 2.0, 1.0);
            sprite.color = float3(0.0);
            return sprite;
        }
        float4 particle = positions[i];
        float4 center = camera.view * float4(particle.xyz, 1.0);
        float2 point = float2(float(corner & 1u), float(corner >> 1u)) - float2(0.5);
        sprite.position = camera.projection * (center + float4(point * (particle.w * camera.appearance.x), 0.0, 0.0));
        float t = smoothstep(0.0, 0.5, length(velocities[i].xyz) / max(camera.appearance.y, 0.000001));
        sprite.color = mix(float3(0.099899, 0.0, 1.0), float3(1.0, 0.376262, 0.177888), t);
        return sprite;
    }

    fragment float4 spriteFragment(Sprite sprite [[stage_in]]) {
        return float4(sprite.color, 1.0);
    }
    """
}
