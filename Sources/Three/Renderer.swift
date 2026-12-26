import Metal
import ThreeCore

@MainActor
public final class Renderer {
    public let device: any MTLDevice
    private let slots = FramePool()
    private let library: any MTLLibrary
    private let sampler: any MTLSamplerState
    private let identity: any MTLBuffer
    private let white: any MTLTexture

    private struct PipelineKey: Hashable {
        let color: MTLPixelFormat
        let blend: Bool
    }

    private struct Buffers {
        let vertices: any MTLBuffer
        let indices: any MTLBuffer
    }

    private final class Frame {
        var depth: (any MTLTexture)?
        var instances: [Int: any MTLBuffer] = [:]
        var uniforms: (any MTLBuffer)?
    }

    private let frames = [Frame(), Frame(), Frame()]
    private var pipelines: [PipelineKey: any MTLRenderPipelineState] = [:]
    private var depthStates: [Bool: any MTLDepthStencilState] = [:]
    private var buffers: [AssetKey: Buffers] = [:]
    private var textures: [AssetKey: any MTLTexture] = [:]
    public var pipelineCount: Int { pipelines.count }
    /// Called after retiring a submitted frame. A backend may omit GPU times.
    public var onFrameComplete: (@MainActor @Sendable (Result<Double?, RenderError>) -> Void)?
    public private(set) var transientBytes = 0
    public private(set) var transientAllocations = 0
    public private(set) var drawCount = 0
    public private(set) var uploadedBytes = 0

    public init(device: any MTLDevice) throws {
        self.device = device
        let unit = Matrix4()
        let record = [unit.x, unit.y, unit.z, unit.w, SIMD4<Float>(repeating: 1)]
        guard let identity = record.withUnsafeBytes({ bytes in
            device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count, options: [])
        }) else { throw RenderError.unsupported("Instance buffer", device: device.name) }
        self.identity = identity
        library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLSamplerDescriptor()
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        guard let sampler = device.makeSamplerState(descriptor: descriptor) else {
            throw RenderError.unsupported("Linear sampler", device: device.name)
        }
        self.sampler = sampler
        white = try Self.upload(device, width: 1, height: 1, bytes: [255, 255, 255, 255], format: .rgba8Unorm)
    }

    @discardableResult
    public func render(_ scene: Scene, camera: Camera, into target: RenderTarget) throws -> Bool {
        try slots.interactive { (lease: consuming FrameLease) in
            try submit(scene, camera: camera, into: target, lease: consume lease)
        }
    }

    /// Acquire the host frame only after there is room. No drawable crosses an await.
    public func capture(_ scene: Scene, camera: Camera, target: () throws -> RenderTarget) async throws {
        try await slots.capture { (lease: consuming FrameLease) in
            try submit(scene, camera: camera, into: target(), lease: consume lease)
        }
    }

    private func submit(_ scene: Scene, camera: Camera, into target: RenderTarget,
                        lease: consuming FrameLease) throws {
        guard let command = target.queue.makeCommandBuffer() else {
            throw RenderError.commandFailed("Cannot allocate command buffer")
        }
        let snapshot = try SceneSnapshot(scene, camera: camera)
        try draw(snapshot.prepared(), lighting: snapshot.lighting, into: target, command: command, frame: frames[lease.slot])
        if let drawable = target.drawable { command.present(drawable) }
        let callback = onFrameComplete
        lease.submit { retire in
            command.addCompletedHandler { buffer in
                withExtendedLifetime(snapshot) {}
                let duration = buffer.gpuEndTime - buffer.gpuStartTime
                let result: Result<Double?, RenderError> = buffer.status == .completed
                    ? .success(duration > 0 ? duration : nil)
                    : .failure(.commandFailed("Metal command buffer failed on " + buffer.device.name))
                Task { @MainActor in
                    retire()
                    callback?(result)
                }
            }
            command.commit()
        }
    }

    /// The caller owns presentation and commit. Use independent transient
    /// storage so an abandoned command cannot exhaust the interactive pool.
    public func encode(_ scene: Scene, camera: Camera, into target: RenderTarget,
                       commandBuffer: any MTLCommandBuffer) throws {
        let snapshot = try SceneSnapshot(scene, camera: camera)
        try draw(snapshot.prepared(), lighting: snapshot.lighting, into: target, command: commandBuffer, frame: Frame())
        commandBuffer.addCompletedHandler { _ in withExtendedLifetime(snapshot) {} }
    }

    private func draw(_ packets: [DrawPacket], lighting: Lighting, into target: RenderTarget,
                      command: any MTLCommandBuffer, frame: Frame) throws {
        guard target.device === device, command.device === device,
              let format = target.pass.colorAttachments[0].texture?.pixelFormat else {
            throw RenderError.invalidTarget("Renderer and target must share a device")
        }
        if lighting.directionalCount > 3 && packets.contains(where: \.lit) {
            throw RenderError.unsupported("More than three directional lights", device: device.name)
        }
        drawCount = 0
        uploadedBytes = 0
        try target.prepareDepth(reusing: &frame.depth)
        let manualTransfer = format == .rgba8Unorm || format == .bgra8Unorm
        guard packets.count <= Int.max / 256 else { throw AssetError.sizeOverflow }
        let size = max(1, packets.count) * 256
        transientBytes = size
        transientAllocations = 0
        if (frame.uniforms?.length ?? 0) < size {
            transientAllocations += 1
            frame.uniforms = device.makeBuffer(length: size, options: .storageModeShared)
        }
        guard let uniforms = frame.uniforms else {
            throw RenderError.unsupported("Draw uniforms", device: device.name)
        }

        var geometryKeys = Set<AssetKey>(), textureKeys = Set<AssetKey>()
        let memory = uniforms.contents()
        for (i, item) in packets.enumerated() {
            let blend = item.alphaMode == .blend
            let cutoff: Float
            if case .mask(let threshold) = item.alphaMode { cutoff = threshold }
            else { cutoff = -1 }
            let options = SIMD4<Float>(item.texture?.flipY == true ? 1 : 0, cutoff,
                                       manualTransfer ? 1 : 0, blend ? 1 : 0)
            let clip = item.clip
            let inverse = item.inverseWorld ?? Matrix4()
            let sign: Float = item.side == .back ? -1 : 1
            let data: [SIMD4<Float>] = [
                clip.x, clip.y, clip.z, clip.w, item.color, options,
                inverse.x * sign, inverse.y * sign, inverse.z * sign,
                SIMD4(lighting.ambient, item.lit ? 1 : 0),
                SIMD4(lighting.first.direction, 0), SIMD4(lighting.first.irradiance, 0),
                SIMD4(lighting.second.direction, 0), SIMD4(lighting.second.irradiance, 0),
                SIMD4(lighting.third.direction, 0), SIMD4(lighting.third.irradiance, 0),
            ]
            data.withUnsafeBytes { bytes in
                memory.advanced(by: i * 256).copyMemory(from: bytes.baseAddress!, byteCount: bytes.count)
            }
            if let instances = item.instances {
                let bytes = instances.count * 16
                if (frame.instances[i]?.length ?? 0) < bytes {
                    frame.instances[i] = device.makeBuffer(length: bytes, options: .storageModeShared)
                    transientAllocations += 1
                }
                guard let buffer = frame.instances[i] else {
                    throw RenderError.unsupported("Instance records", device: device.name)
                }
                instances.withUnsafeBytes {
                    buffer.contents().copyMemory(from: $0.baseAddress!, byteCount: bytes)
                }
                transientBytes += bytes
            }
            geometryKeys.insert(item.geometryKey)
            if buffers[item.geometryKey] == nil {
                buffers[item.geometryKey] = try Buffers(vertices: buffer(item.geometry.packed),
                                                        indices: buffer(item.geometry.indices))
            }
            if let texture = item.texture {
                textureKeys.insert(texture.key)
                if textures[texture.key] == nil {
                    textures[texture.key] = try Self.upload(device, width: texture.width, height: texture.height,
                        bytes: texture.rgba, format: texture.colorSpace == .sRGB ? .rgba8Unorm_srgb : .rgba8Unorm)
                    uploadedBytes += texture.rgba.count
                }
            }
            try preparePipeline(format, blend: blend, write: item.depthWrite)
        }
        buffers = buffers.filter { geometryKeys.contains($0.key) }
        textures = textures.filter { textureKeys.contains($0.key) }
        let pass = try RenderPass(command, target: target)
        let encoder = pass.encoder
        for (i, item) in packets.enumerated() {
            let key = PipelineKey(color: format, blend: item.alphaMode == .blend)
            guard let pipeline = pipelines[key], let geometry = buffers[item.geometryKey] else {
                throw RenderError.commandFailed("Missing prepared resources")
            }
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(depthStates[item.depthWrite])
            encoder.setFrontFacing(item.mirrored ? .clockwise : .counterClockwise)
            switch item.side {
            case .front: encoder.setCullMode(.back)
            case .back: encoder.setCullMode(.front)
            case .double: encoder.setCullMode(.none)
            }
            encoder.setVertexBuffer(geometry.vertices, offset: 0, index: 0)
            encoder.setVertexBuffer(uniforms, offset: i * 256, index: 1)
            encoder.setVertexBuffer(item.instances == nil ? identity : frame.instances[i], offset: 0, index: 2)
            encoder.setFragmentBuffer(uniforms, offset: i * 256, index: 1)
            encoder.setFragmentTexture(item.texture.flatMap { textures[$0.key] } ?? white, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: item.geometry.indices.count,
                indexType: .uint32, indexBuffer: geometry.indices, indexBufferOffset: 0,
                instanceCount: item.instances.map { $0.count / 5 } ?? 1)
            drawCount += 1
        }
        pass.finish()
    }

    private func buffer<T>(_ values: [T]) throws -> any MTLBuffer {
        try values.withUnsafeBytes { bytes in
            guard let address = bytes.baseAddress,
                  let buffer = device.makeBuffer(bytes: address, length: bytes.count, options: []) else {
                throw RenderError.unsupported("Geometry buffers", device: device.name)
            }
            uploadedBytes += bytes.count
            return buffer
        }
    }

    private static func upload(_ device: any MTLDevice, width: Int, height: Int,
                               bytes: [UInt8], format: MTLPixelFormat) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RenderError.unsupported("Texture format \(format)", device: device.name)
        }
        bytes.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: width * 4)
        }
        return texture
    }

    private func preparePipeline(_ format: MTLPixelFormat, blend: Bool, write: Bool) throws {
        // One shader variant and layout, always single-sample with depth32Float.
        let key = PipelineKey(color: format, blend: blend)
        if pipelines[key] == nil {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "meshVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "meshFragment")
            descriptor.depthAttachmentPixelFormat = .depth32Float
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = format
            color.isBlendingEnabled = blend
            color.sourceRGBBlendFactor = .sourceAlpha
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.sourceAlphaBlendFactor = .one
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipelines[key] = try device.makeRenderPipelineState(descriptor: descriptor)
        }
        if depthStates[write] == nil {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.isDepthWriteEnabled = write
            descriptor.depthCompareFunction = .lessEqual
            guard let state = device.makeDepthStencilState(descriptor: descriptor) else {
                throw RenderError.unsupported("Depth testing", device: device.name)
            }
            depthStates[write] = state
        }
    }
}
