import Metal
import ThreeCore

/// Encodes a scene into Metal command buffers. Reuse the renderer across
/// frames to share pipelines, textures and geometry on the same device.
@MainActor
public final class Renderer {
    public let device: any MTLDevice
    private let slots = FramePool()
    private let library: any MTLLibrary
    private var samplers: [TextureSampling: any MTLSamplerState] = [:]
    private let identity: any MTLBuffer
    public var toneMapping: ToneMapping = .none
    /// Linear input multiplier for the tone mapping operator. Zero produces
    /// black. The multiplier has no effect when tone mapping is disabled.
    public var toneMappingExposure: Float = 1
    private var environment: (any MTLTexture)?
    private var brdf: (any MTLTexture)?
    private let white: any MTLTexture

    private struct PipelineKey: Hashable {
        let color: MTLPixelFormat
        let blend: Bool
        let samples: Int
        let basic: Bool
        let receiver: Bool
        let lambert: Bool

        init(color: MTLPixelFormat, samples: Int, item: DrawPacket, toneMapping: ToneMapping, shadows: Bool) {
            self.color = color
            self.samples = samples
            blend = item.alphaMode == .blend
            receiver = shadows && item.receiveShadow && item.lit
            lambert = item.lit && !receiver && item.alphaMode == .opaque
            basic = item.alphaMode == .opaque && item.instances == nil && toneMapping == .none
                && !item.lit && !item.standard && !item.sky
        }
    }

    private struct Buffers {
        let vertices: any MTLBuffer
        let indices: any MTLBuffer
        let indexType: MTLIndexType
        // Retain a reference to the immutable index array only while the
        // topology has a fixed size. Mutable buffers never cross frame slots.
        let indexData: [UInt32]?
        let immutableVersion: UInt64?
    }

    private struct Stream {
        let version: UInt64
        let vertices: any MTLBuffer
        let indices: (any MTLBuffer)?
    }

    private final class Frame {
        var depth: (any MTLTexture)?
        var shadowMap: (any MTLTexture)?
        var instances: [Int: any MTLBuffer] = [:]
        var streams: [UInt64: Stream] = [:]
        var uniforms: (any MTLBuffer)?
    }

    private var shadowPass: ShadowPass?
    // Each scene pass needs distinct CPU-written buffers until the whole
    // command retires. A slot can reuse the same sequence on its next frame.
    private var frames = [[Frame()], [Frame()], [Frame()]]
    private var encoding: (command: any MTLCommandBuffer, slot: Int, next: Int)?
    private var pipelines: [PipelineKey: any MTLRenderPipelineState] = [:]
    private var depthStates: [Bool: any MTLDepthStencilState] = [:]
    private var buffers: [UInt64: Buffers] = [:]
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
        samplers[TextureSampling()] = sampler
        white = try Self.upload(device, width: 1, height: 1, bytes: [255, 255, 255, 255], format: .rgba8Unorm)
    }

    private static let brdfTable: [UInt16] = {
        var table: [UInt16] = []
        for i in stride(from: 0, to: environmentBRDF.count, by: 2) {
            table += [environmentBRDF[i], environmentBRDF[i + 1], 0, 0]
        }
        return table
    }()

    /// Six prefiltered RGBA16Float cube levels, +X, -X, +Y, -Y, +Z, -Z
    /// in three columns and two rows per level, largest face first (256px).
    public func setEnvironment(rgba16Float bytes: [UInt8]) throws {
        guard bytes.count == 768 * 1008 * 8 else { throw AssetError.invalidDimension }
        let texture = try Self.upload(device, width: 768, height: 1008, bytes: bytes, format: .rgba16Float)
        // The second mip occupies only the left half of this row. Keep the
        // BRDF table in unused space so it costs no extra sampler or binding.
        Self.brdfTable.withUnsafeBytes { data in
            texture.replace(region: MTLRegionMake2D(512, 512, 16, 16), mipmapLevel: 0,
                            withBytes: data.baseAddress!, bytesPerRow: 16 * 8)
        }
        environment = texture
    }

    /// Submits an interactive frame and presents its drawable when supplied.
    /// Returns false if all frame slots are busy. Use capture for a frame that must be submitted.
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
        try draw(snapshot, into: target, command: command, frame: frames[lease.slot][0])
        commit(command, into: target, retaining: snapshot, lease: consume lease)
    }

    /// Submit several scene and postprocessing passes as one interactive frame.
    /// Encode into the supplied command buffer. Presentation, submission and
    /// the completion callback belong to the renderer.
    @discardableResult
    public func render(into target: RenderTarget, encode: (any MTLCommandBuffer) throws -> Void) throws -> Bool {
        guard target.device === device else { throw RenderError.invalidTarget("Mismatched devices") }
        return try slots.interactive { (lease: consuming FrameLease) in
            guard let command = target.queue.makeCommandBuffer() else {
                throw RenderError.commandFailed("Cannot allocate command buffer")
            }
            let previous = encoding
            encoding = (command, lease.slot, 0)
            defer { encoding = previous }
            try encode(command)
            commit(command, into: target, retaining: nil, lease: consume lease)
        }
    }

    private func commit(_ command: any MTLCommandBuffer, into target: RenderTarget,
                        retaining snapshot: SceneSnapshot?, lease: consuming FrameLease) {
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

    /// The caller owns presentation and commit. For a command supplied by
    /// render(into:encode:), reuse the retired buffers for this pass. An
    /// external command uses independent storage and cannot hold a slot.
    public func encode(_ scene: Scene, camera: Camera, into target: RenderTarget,
                       commandBuffer: any MTLCommandBuffer) throws {
        let snapshot = try SceneSnapshot(scene, camera: camera)
        let frame: Frame
        if let scope = encoding, scope.command === commandBuffer {
            if frames[scope.slot].count == scope.next { frames[scope.slot].append(Frame()) }
            frame = frames[scope.slot][scope.next]
            encoding?.next += 1
        } else {
            frame = Frame()
        }
        try draw(snapshot, into: target, command: commandBuffer, frame: frame)
        commandBuffer.addCompletedHandler { _ in withExtendedLifetime(snapshot) {} }
    }

    private func draw(_ snapshot: SceneSnapshot, into target: RenderTarget,
                      command: any MTLCommandBuffer, frame: Frame) throws {
        guard target.device === device, command.device === device,
              let format = target.pass.colorAttachments[0].texture?.pixelFormat else {
            throw RenderError.invalidTarget("Renderer and target must share a device")
        }
        let lighting = snapshot.lighting
        var packets = snapshot.prepared()
        let visibleCount = packets.count
        if lighting.directionalCount + lighting.points.count > 3 &&
            packets.contains(where: { $0.lit || $0.standard }) {
            let reason = lighting.points.isEmpty ? "More than three directional lights"
                : "More than three directional and point lights combined"
            throw RenderError.unsupported(reason, device: device.name)
        }
        // Write directional lights first so shadow indices keep their meaning.
        // A negative cutoff marks a directional light (-1) or unused slot (-2).
        func light(_ index: Int) -> (SIMD4<Float>, SIMD4<Float>) {
            if index < lighting.directionalCount {
                let sun = index == 0 ? lighting.first : (index == 1 ? lighting.second : lighting.third)
                return (SIMD4(sun.direction, 0), SIMD4(sun.irradiance, -1))
            }
            let offset = index - lighting.directionalCount
            guard offset < lighting.points.count else { return (.zero, [0, 0, 0, -2]) }
            let point = lighting.points[offset]
            return (SIMD4(point.position, point.decay), SIMD4(point.intensity, point.distance))
        }
        let first = light(0), second = light(1), third = light(2)
        drawCount = 0
        uploadedBytes = 0
        try target.prepareDepth(reusing: &frame.depth)
        let manualTransfer = format == .rgba8Unorm || format == .bgra8Unorm
        if environment == nil {
            if packets.contains(where: { $0.sky && $0.texture == nil }) {
                throw RenderError.invalidTarget("Sky needs a map or a prefiltered environment")
            }
            if brdf == nil, packets.contains(where: \.standard) {
                let bytes = Self.brdfTable.withUnsafeBytes { Array($0) }
                brdf = try Self.upload(device, width: 16, height: 16, bytes: bytes, format: .rgba16Float)
            }
        }
        // Prepare geometry once for the union of both frusta. The color pass
        // keeps its original ordering and never draws shadow-only casters.
        var casters = [Int]()
        if let shadow = lighting.shadow, packets.contains(where: { $0.receiveShadow && $0.lit }) {
            let visible = Dictionary(uniqueKeysWithValues: packets.indices.map { (packets[$0].id, $0) })
            for packet in snapshot.packets where shadow.includes(packet) {
                guard packet.alphaMode == .opaque else {
                    throw RenderError.unsupported("Non-opaque shadow caster", device: device.name)
                }
                if let index = visible[packet.id] {
                    casters.append(index)
                } else {
                    casters.append(packets.count)
                    packets.append(packet)
                }
            }
        }
        let shadow = casters.isEmpty ? nil : lighting.shadow
        if shadow != nil, shadowPass == nil { shadowPass = try ShadowPass(device: device) }
        let stride = 512
        guard packets.count <= Int.max / stride else { throw AssetError.sizeOverflow }
        let size = max(1, packets.count) * stride
        transientBytes = size
        transientAllocations = 0
        if (frame.uniforms?.length ?? 0) < size {
            transientAllocations += 1
            frame.uniforms = device.makeBuffer(length: size, options: .storageModeShared)
        }
        guard let uniforms = frame.uniforms else {
            throw RenderError.unsupported("Draw uniforms", device: device.name)
        }

        var geometryIDs = Set<UInt64>(), textureKeys = Set<AssetKey>()
        let memory = uniforms.contents()
        for (i, item) in packets.enumerated() {
            let blend = item.alphaMode == .blend
            let cutoff: Float
            if case .mask(let threshold) = item.alphaMode { cutoff = threshold }
            else { cutoff = -1 }
            let options = SIMD4<Float>(item.texture?.flipY == true ? 1 : 0, cutoff,
                                       item.side == .double ? 1 : 0, environment == nil ? 0 : 1)
            let output = SIMD4<Float>(toneMapping.shaderMode, max(0, toneMappingExposure),
                                      manualTransfer ? 1 : 0, blend ? 1 : 0)
            let clip = item.clip
            let inverse = item.inverseWorld ?? Matrix4()
            let sign: Float = item.side == .back ? -1 : 1
            var data: [SIMD4<Float>] = [
                clip.x, clip.y, clip.z, clip.w, item.color, options,
                inverse.x * sign, inverse.y * sign, inverse.z * sign,
                SIMD4(lighting.ambient, item.lit ? 1 : 0),
                first.0, first.1, second.0, second.1, third.0, third.1,
                item.model.x, item.model.y, item.model.z, item.model.w,
                SIMD4(item.eye, 0), output,
                item.surface, SIMD4(item.emission, item.occlusion == nil ? 0 : 1),
            ]
            if let shadow {
                let light = shadow.clip
                data += [light.x, light.y, light.z, light.w,
                         SIMD4(shadow.bias, shadow.normalBias, 0.5 / Float(shadow.mapSize), Float(shadow.lightIndex))]
            }
            data.withUnsafeBytes { bytes in
                memory.advanced(by: i * stride).copyMemory(from: bytes.baseAddress!, byteCount: bytes.count)
            }
            if let instances = item.instances {
                let bytes = item.instanceCount * 5 * MemoryLayout<SIMD4<Float>>.stride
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
            if geometryIDs.insert(item.geometryKey.id).inserted {
                try prepareGeometry(item, frame: frame)
            }
            guard i < visibleCount else { continue }
            for texture in [item.texture, item.occlusion, item.emissiveMap].compactMap({ $0 }) {
                try prepareSampler(texture.sampling)
                textureKeys.insert(texture.key)
                if textures[texture.key] == nil {
                    let uploaded = try Self.upload(device, width: texture.width, height: texture.height,
                        bytes: texture.rgba, format: texture.colorSpace == .sRGB ? .rgba8Unorm_srgb : .rgba8Unorm,
                        mipmapped: texture.sampling.mip != nil)
                    if texture.sampling.mip != nil {
                        guard let blit = command.makeBlitCommandEncoder() else {
                            throw RenderError.commandFailed("Cannot generate mipmaps")
                        }
                        blit.generateMipmaps(for: uploaded)
                        blit.endEncoding()
                    }
                    textures[texture.key] = uploaded
                    uploadedBytes += texture.rgba.count
                }
            }
            let key = PipelineKey(color: format, samples: target.samples, item: item,
                                  toneMapping: toneMapping, shadows: shadow != nil)
            try preparePipeline(key, write: item.depthWrite)
        }
        buffers = buffers.filter { geometryIDs.contains($0.key) }
        frame.streams = frame.streams.filter { geometryIDs.contains($0.key) }
        textures = textures.filter { textureKeys.contains($0.key) }
        func drawGeometry(_ i: Int, _ geometry: Buffers, side: Side, basic: Bool = false, on encoder: any MTLRenderCommandEncoder) {
            let item = packets[i]
            encoder.setFrontFacing(item.mirrored ? .clockwise : .counterClockwise)
            switch side {
            case .front: encoder.setCullMode(.back)
            case .back: encoder.setCullMode(.front)
            case .double: encoder.setCullMode(.none)
            }
            encoder.setVertexBuffer(geometry.vertices, offset: 0, index: 0)
            encoder.setVertexBuffer(uniforms, offset: i * stride, index: 1)
            if !basic {
                encoder.setVertexBuffer(item.instances == nil ? identity : frame.instances[i], offset: 0, index: 2)
            }
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: item.geometry.indices.count,
                indexType: geometry.indexType, indexBuffer: geometry.indices, indexBufferOffset: 0,
                instanceCount: item.instanceCount)
            drawCount += 1
        }

        if let shadow, let pass = shadowPass {
            let encoder = try pass.begin(command, size: shadow.mapSize, map: &frame.shadowMap)
            defer { encoder.endEncoding() }
            for i in casters {
                guard let geometry = buffers[packets[i].geometryKey.id] else {
                    throw RenderError.commandFailed("Missing shadow caster")
                }
                drawGeometry(i, geometry, side: packets[i].shadowSide, on: encoder)
            }
        } else {
            frame.shadowMap = nil
        }

        let pass = try RenderPass(command, target: target)
        let encoder = pass.encoder
        for (i, item) in packets.prefix(visibleCount).enumerated() {
            let key = PipelineKey(color: format, samples: target.samples, item: item,
                                  toneMapping: toneMapping, shadows: shadow != nil)
            guard let pipeline = pipelines[key], let geometry = buffers[item.geometryKey.id] else {
                throw RenderError.commandFailed("Missing prepared resources")
            }
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(depthStates[item.depthWrite])
            encoder.setFragmentBuffer(uniforms, offset: i * stride, index: 1)
            encoder.setFragmentTexture(item.texture.flatMap { textures[$0.key] } ?? white, index: 0)
            encoder.setFragmentSamplerState(samplers[item.texture?.sampling ?? TextureSampling()], index: 0)
            if key.receiver {
                encoder.setFragmentTexture(frame.shadowMap, index: 1)
            } else if !key.basic && !key.lambert {
                encoder.setFragmentTexture(item.occlusion.flatMap { textures[$0.key] } ?? white, index: 1)
                encoder.setFragmentTexture(environment ?? brdf ?? white, index: 2)
                encoder.setFragmentTexture(item.emissiveMap.flatMap { textures[$0.key] } ?? white, index: 3)
                encoder.setFragmentSamplerState(samplers[item.emissiveMap?.sampling ?? TextureSampling()], index: 3)
                encoder.setFragmentSamplerState(samplers[item.occlusion?.sampling ?? TextureSampling()], index: 1)
                encoder.setFragmentSamplerState(samplers[TextureSampling()], index: 2)
            }
            drawGeometry(i, geometry, side: item.side, basic: key.basic, on: encoder)
        }
        pass.finish()
    }

    private func prepareGeometry(_ item: DrawPacket, frame: Frame) throws {
        let key = item.geometryKey
        let data = item.geometry
        guard let previous = buffers[key.id] else {
            buffers[key.id] = try Buffers(vertices: buffer(data.packed), indices: buffer(data.indices),
                                          indexType: .uint32, indexData: data.indices, immutableVersion: key.version)
            return
        }
        guard previous.immutableVersion != key.version else { return }

        // A change switches the geometry to per-slot vertex storage. Only the
        // retired slot belongs to us. External commands use a fresh Frame
        // because its caller can hold the command buffer for an arbitrary time.
        let stream = frame.streams[key.id]
        let variable = previous.indexData?.count != data.indices.count
        let changed = stream?.version != key.version
        let vertices = try update(data.packed, reusing: stream?.vertices, changed: changed, variable: variable)

        let indices: any MTLBuffer
        let indexType: MTLIndexType
        if let original = previous.indexData, !variable {
            // A skinned model needs no extra capacity or per-slot indices.
            // Changing the order alone replaces the immutable index buffer.
            indices = data.indices == original ? previous.indices : try buffer(data.indices)
            indexType = .uint32
        } else if data.vertexCount <= Int(UInt16.max) + 1 {
            // GeometryData validated every index against the vertex count.
            // Fill the mapped storage directly, including four-byte alignment
            // for a trailing odd index on backends that upload whole words.
            indexType = .uint16
            let count = data.indices.count
            indices = try update(size: (count + count % 2) * 2, reusing: stream?.indices,
                                 changed: changed, variable: true) { memory in
                let output = memory.bindMemory(to: UInt16.self, capacity: count + count % 2)
                for i in data.indices.indices { output[i] = UInt16(truncatingIfNeeded: data.indices[i]) }
                if count % 2 == 1 { output[count] = 0 }
            }
        } else {
            indexType = .uint32
            indices = try update(data.indices, reusing: stream?.indices, changed: changed, variable: true)
        }
        frame.streams[key.id] = Stream(version: key.version, vertices: vertices, indices: variable ? indices : nil)
        buffers[key.id] = Buffers(vertices: vertices, indices: indices, indexType: indexType,
                                  indexData: variable ? nil : data.indices, immutableVersion: nil)
    }

    private func update<T>(_ values: [T], reusing storage: (any MTLBuffer)?,
                           changed: Bool, variable: Bool) throws -> any MTLBuffer {
        try values.withUnsafeBytes { source in
            try update(size: source.count, reusing: storage, changed: changed, variable: variable) {
                $0.copyMemory(from: source.baseAddress!, byteCount: source.count)
            }
        }
    }

    private func update(size: Int, reusing storage: (any MTLBuffer)?, changed: Bool,
                        variable: Bool, write: (UnsafeMutableRawPointer) -> Void) throws -> any MTLBuffer {
        let target: any MTLBuffer
        if let storage, storage.length >= size, storage.length / 2 <= size {
            target = storage
            transientBytes += target.length
            if !changed { return target }
        } else {
            // Reserve an extra sixteenth for a mesh with changing topology.
            // Return excess memory after a drop to less than half capacity.
            let extra = variable ? size / 64 * 4 : 0
            let capacity = extra <= Int.max - size ? size + extra : size
            guard let buffer = device.makeBuffer(length: capacity, options: .storageModeShared) else {
                throw RenderError.unsupported("Dynamic geometry storage", device: device.name)
            }
            target = buffer
            transientBytes += capacity
            transientAllocations += 1
        }
        write(target.contents())
        uploadedBytes += size
        return target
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
                               bytes: [UInt8], format: MTLPixelFormat, mipmapped: Bool = false) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: mipmapped)
        descriptor.usage = mipmapped ? [.shaderRead, .renderTarget] : .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RenderError.unsupported("Texture format \(format)", device: device.name)
        }
        bytes.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: width * (format == .rgba16Float ? 8 : 4))
        }
        return texture
    }

    private func prepareSampler(_ key: TextureSampling) throws {
        guard samplers[key] == nil else { return }
        func addressMode(_ value: TextureSampling.Wrap) -> MTLSamplerAddressMode {
            switch value {
            case .clampToEdge: .clampToEdge
            case .repeatUV: .repeat
            case .mirroredRepeat: .mirrorRepeat
            }
        }
        let descriptor = MTLSamplerDescriptor()
        descriptor.sAddressMode = addressMode(key.wrapS)
        descriptor.tAddressMode = addressMode(key.wrapT)
        descriptor.magFilter = key.mag == .linear ? .linear : .nearest
        descriptor.minFilter = key.min == .linear ? .linear : .nearest
        if let mip = key.mip { descriptor.mipFilter = mip == .linear ? .linear : .nearest }
        guard let state = device.makeSamplerState(descriptor: descriptor) else {
            throw RenderError.unsupported("Texture sampling", device: device.name)
        }
        samplers[key] = state
    }

    // GeometryData packs float3 into 12 bytes. Describe that storage directly
    // so Metal and the browser use the same fixed-function vertex fetch.
    static func vertexDescriptor(instances: Bool) -> MTLVertexDescriptor {
        let descriptor = MTLVertexDescriptor()
        descriptor.layouts[0].stride = GeometryData.stride
        for (i, attribute) in GeometryData.attributes.enumerated() {
            descriptor.attributes[i].bufferIndex = 0
            descriptor.attributes[i].offset = attribute.offset
            descriptor.attributes[i].format = attribute.format == .float3 ? .float3 : .float2
        }
        if instances {
            // Four columns of the transform followed by the color multiplier.
            // Ordinary meshes bind a single identity record in the same slot.
            let column = MemoryLayout<SIMD4<Float>>.stride
            descriptor.layouts[2].stride = 5 * column
            descriptor.layouts[2].stepFunction = .perInstance
            descriptor.layouts[2].stepRate = 1
            for i in 0..<5 {
                descriptor.attributes[4 + i].bufferIndex = 2
                descriptor.attributes[4 + i].offset = i * column
                descriptor.attributes[4 + i].format = .float4
            }
        }
        return descriptor
    }

    private func preparePipeline(_ key: PipelineKey, write: Bool) throws {
        if pipelines[key] == nil {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.rasterSampleCount = key.samples
            descriptor.vertexDescriptor = Self.vertexDescriptor(instances: !key.basic)
            descriptor.vertexFunction = library.makeFunction(name: key.basic ? "basicVertex" : "meshVertex")
            descriptor.fragmentFunction = key.receiver ? shadowPass?.receiver
                : library.makeFunction(name: key.basic ? "basicFragment" : key.lambert ? "lambertFragment" : "meshFragment")
            descriptor.depthAttachmentPixelFormat = .depth32Float
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = key.color
            color.isBlendingEnabled = key.blend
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
