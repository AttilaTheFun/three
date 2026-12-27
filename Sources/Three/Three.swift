import ThreeCore
import Metal

public typealias Matrix4 = ThreeCore.Matrix4

/// A failure to prepare or submit a Metal frame. Check the device, the requested rendering
/// features and the attachments in the render target.
public enum RenderError: Error, Equatable {
    case missingDevice(String)
    case unsupported(String, device: String)
    case invalidTarget(String)
    case commandFailed(String)
}

/// Borrow the host's attachments for one synchronous encoding operation.
public struct RenderTarget {
    public let device: any MTLDevice
    public let queue: any MTLCommandQueue
    public let pass: MTLRenderPassDescriptor
    public let drawable: (any MTLDrawable)?
    public let width: Int
    public let height: Int
    let samples: Int

    public init(queue: any MTLCommandQueue, pass: MTLRenderPassDescriptor,
                drawable: (any MTLDrawable)? = nil) throws {
        guard let color = pass.colorAttachments[0].texture, color.device === queue.device,
              color.width > 0, color.height > 0 else {
            throw RenderError.invalidTarget("Expected a color attachment on the queue's device")
        }
        samples = color.sampleCount
        if samples != 1 {
            let attachment = pass.colorAttachments[0]!
            guard samples == 4, color.textureType == .type2DMultisample,
                  attachment.storeAction == .multisampleResolve,
                  let resolve = attachment.resolveTexture, resolve.device === queue.device,
                  resolve.width == color.width, resolve.height == color.height,
                  resolve.sampleCount == 1, resolve.pixelFormat == color.pixelFormat else {
                throw RenderError.invalidTarget("Expected a matching 4× color resolve")
            }
        }
        self.device = queue.device
        self.queue = queue
        self.pass = pass
        self.drawable = drawable
        width = color.width
        height = color.height
    }

    public static func offscreen(queue: any MTLCommandQueue, width: Int, height: Int) throws -> Self {
        guard width > 0, height > 0 else { throw RenderError.invalidTarget("Empty capture") }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = queue.device.makeTexture(descriptor: descriptor) else {
            throw RenderError.unsupported("RGBA8 capture", device: queue.device.name)
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        return try Self(queue: queue, pass: pass)
    }

    func prepareDepth(reusing cached: inout (any MTLTexture)?) throws {
        if let existing = pass.depthAttachment.texture {
            guard existing.width == width, existing.height == height, existing.device === device,
                  existing.pixelFormat == .depth32Float, existing.sampleCount == samples else {
                throw RenderError.invalidTarget("Incompatible depth attachment")
            }
            return
        }
        if cached?.width != width || cached?.height != height || cached?.sampleCount != samples {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
            if samples > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = samples
            }
            descriptor.storageMode = .private
            descriptor.usage = .renderTarget
            cached = device.makeTexture(descriptor: descriptor)
        }
        guard let cached else {
            throw RenderError.unsupported("depth32Float", device: device.name)
        }
        pass.depthAttachment.texture = cached
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
    }
}

/// The scoped pass also ends on an error path.
struct RenderPass: ~Copyable {
    let encoder: any MTLRenderCommandEncoder

    init(_ command: any MTLCommandBuffer, target: RenderTarget) throws {
        guard command.device === target.device,
              let encoder = command.makeRenderCommandEncoder(descriptor: target.pass) else {
            throw RenderError.invalidTarget("Cannot begin render pass")
        }
        self.encoder = encoder
    }

    consuming func finish() { /* deinit ends the pass */ }
    deinit { encoder.endEncoding() }
}

public typealias Vector3 = ThreeCore.Vector3
public typealias Euler = ThreeCore.Euler
public typealias Quaternion = ThreeCore.Quaternion
public typealias Object3D = ThreeCore.Object3D
public typealias Layers = ThreeCore.Layers
public typealias Group = ThreeCore.Group
public typealias Scene = ThreeCore.Scene
public typealias Camera = ThreeCore.Camera
public typealias PerspectiveCamera = ThreeCore.PerspectiveCamera
public typealias OrthographicCamera = ThreeCore.OrthographicCamera
public typealias Geometry = ThreeCore.Geometry
public typealias GeometryData = ThreeCore.GeometryData
public typealias Vertex = ThreeCore.Vertex
public typealias BoxGeometry = ThreeCore.BoxGeometry
public typealias TorusKnotGeometry = ThreeCore.TorusKnotGeometry
public typealias IcosahedronGeometry = ThreeCore.IcosahedronGeometry
public typealias BufferGeometry<Record> = ThreeCore.BufferGeometry<Record>
public typealias Mesh = ThreeCore.Mesh
public typealias Texture = ThreeCore.Texture
public typealias Material = ThreeCore.Material
public typealias MeshBasicMaterial = ThreeCore.MeshBasicMaterial
public typealias AlphaMode = ThreeCore.AlphaMode
public typealias Side = ThreeCore.Side
public typealias ColorSpace = ThreeCore.ColorSpace
public typealias AssetError = ThreeCore.AssetError
public typealias SceneError = ThreeCore.SceneError
public typealias MeshLambertMaterial = ThreeCore.MeshLambertMaterial
public typealias AmbientLight = ThreeCore.AmbientLight
public typealias PointLight = ThreeCore.PointLight
public typealias DirectionalLight = ThreeCore.DirectionalLight
public typealias DirectionalLightShadow = ThreeCore.DirectionalLightShadow
public typealias Ray = ThreeCore.Ray
public typealias Raycaster = ThreeCore.Raycaster
public typealias Intersection = ThreeCore.Intersection
public typealias InstancedMesh = ThreeCore.InstancedMesh
public typealias MarchingCubes = ThreeCore.MarchingCubes
public typealias MeshSurfaceSampler = ThreeCore.MeshSurfaceSampler
public typealias DecodedImage = ThreeCore.DecodedImage
public typealias GLTF = ThreeCore.GLTF
public typealias GLTFLoader = ThreeCore.GLTFLoader
public typealias GLTFError = ThreeCore.GLTFError
public typealias AnimationClip = ThreeCore.AnimationClip
public typealias AnimationMixer = ThreeCore.AnimationMixer
public typealias MeshStandardMaterial = ThreeCore.MeshStandardMaterial
public typealias SkyMaterial = ThreeCore.SkyMaterial
public typealias ToneMapping = ThreeCore.ToneMapping
public typealias TextureSampling = ThreeCore.TextureSampling
