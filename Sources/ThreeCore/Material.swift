/// How Three interprets a texture’s RGB values. Use .sRGB for a typical color photograph and
/// .linear for data such as an occlusion map.
public enum ColorSpace: Sendable { case sRGB, linear }
/// Controls how a surface uses alpha. Choose .opaque to ignore it, .mask(cutoff: 0.5) for
/// cutouts, or .blend for partial transparency.
public enum AlphaMode: Sendable, Equatable { case opaque, mask(cutoff: Float), blend }
/// Which faces of a mesh are visible. The default is .front. Use .double for a thin surface such
/// as a leaf that should be visible from either side.
public enum Side: Sendable { case front, back, double }

/// Controls how the renderer filters a texture and samples outside its edges. The default uses
/// linear filtering, clamps both axes to the edge and disables mip filtering.
public struct TextureSampling: Sendable, Hashable {
    public enum Wrap: Sendable, Hashable { case clampToEdge, repeatUV, mirroredRepeat }
    public enum Filter: Sendable, Hashable { case linear, nearest }
    public var wrapS, wrapT: Wrap
    public var min, mag: Filter
    public var mip: Filter?

    public init(wrapS: Wrap = .clampToEdge, wrapT: Wrap = .clampToEdge,
                min: Filter = .linear, mag: Filter = .linear, mip: Filter? = nil) {
        self.wrapS = wrapS
        self.wrapT = wrapT
        self.min = min
        self.mag = mag
        self.mip = mip
    }
}

/// An RGBA image that materials can share. Use Texture.image(width:height:rgba:) for decoded
/// sRGB pixels with a top-left origin. Replace the pixels in place to update every material
/// using it.
public final class Texture: Asset {
    public let width, height: Int
    public private(set) var rgba: [UInt8]
    public var colorSpace: ColorSpace { didSet { changed() } }
    public var sampling = TextureSampling() { didSet { changed() } }
    public var flipY: Bool { didSet { changed() } }

    public init(width: Int, height: Int, rgba: [UInt8], colorSpace: ColorSpace = .linear,
                flipY: Bool = false) throws {
        guard width > 0, height > 0 else { throw AssetError.invalidDimension }
        guard width <= Int.max / 4 / height else { throw AssetError.sizeOverflow }
        guard rgba.count == width * height * 4 else { throw AssetError.invalidAttribute("RGBA8 length") }
        self.width = width
        self.height = height
        self.rgba = rgba
        self.colorSpace = colorSpace
        self.flipY = flipY
    }

    /// A decoded, top-left-origin RGBA8 color image, as used by TextureLoader.
    public static func image(width: Int, height: Int, rgba: [UInt8]) throws -> Texture {
        try Texture(width: width, height: height, rgba: rgba, colorSpace: .sRGB, flipY: true)
    }

    public func replace(rgba: [UInt8]) throws {
        guard self.rgba.count == rgba.count else { throw AssetError.invalidAttribute("RGBA8 length") }
        self.rgba = rgba
        changed()
    }

    public func clone() -> Texture {
        // The initializer's length invariant holds for every replacement.
        let copy = try! Texture(width: width, height: height, rgba: rgba, colorSpace: colorSpace, flipY: flipY)
        copy.sampling = sampling
        return copy
    }
}

/// The surface settings a mesh uses to draw its geometry. Meshes sharing a material share
/// changes to its color, texture and transparency.
public class Material: Asset {
    public var color: Vector3 { didSet { changed() } }
    public var map: Texture? { didSet { changed() } }
    public var alphaMode: AlphaMode = .opaque { didSet { changed() } }
    public var opacity: Float = 1 { didSet { changed() } }
    public var side: Side = .front { didSet { changed() } }
    /// Override which faces cast shadows. By default, single-sided meshes
    /// cast from the opposite side and double-sided meshes cast from both.
    public var shadowSide: Side? { didSet { changed() } }
    public var depthWrite: Bool? { didSet { changed() } }

    public init(color: Vector3 = [1, 1, 1], map: Texture? = nil) {
        self.color = color
        self.map = map
    }

    public func clone() -> Material {
        let copy: Material
        if let standard = self as? MeshStandardMaterial {
            let next = MeshStandardMaterial(color: color, map: map)
            next.roughness = standard.roughness
            next.metalness = standard.metalness
            next.emissive = standard.emissive
            next.emissiveMap = standard.emissiveMap
            next.aoMap = standard.aoMap
            next.aoUsesUV1 = standard.aoUsesUV1
            copy = next
        } else if self is SkyMaterial {
            copy = SkyMaterial()
            copy.map = map
        } else {
            copy = self is MeshLambertMaterial ? MeshLambertMaterial(color: color, map: map) : MeshBasicMaterial(color: color, map: map)
        }
        copy.alphaMode = alphaMode
        copy.opacity = opacity
        copy.side = side
        copy.shadowSide = shadowSide
        copy.depthWrite = depthWrite
        return copy
    }
}

/// Draws a color or texture independently of scene lighting. Use MeshBasicMaterial(map: texture)
/// to show an image or supply a color to tint it.
public final class MeshBasicMaterial: Material {}
/// A matte surface lit by ambient, directional and point lights. Try
/// MeshLambertMaterial(color: [1, 0.5, 0]) on a box and add a DirectionalLight.
public final class MeshLambertMaterial: Material {}

/// A scene node that draws a geometry with a material. Create a visible cube with Mesh(geometry:
/// BoxGeometry(), material: MeshBasicMaterial()) and add it to a scene.
public class Mesh: Object3D {
    /// Include this opaque mesh in directional shadow maps.
    public var castShadow = false
    /// Apply directional shadows to this Lambert material's direct lighting.
    public var receiveShadow = false
    public var geometry: Geometry
    public var material: Material

    public init(geometry: Geometry, material: Material) {
        self.geometry = geometry
        self.material = material
        super.init()
    }
}

/// A metallic-roughness surface lit by direct lights, ambient light or a prefiltered environment.
public final class MeshStandardMaterial: Material {
    public var metalness: Float = 0 { didSet { changed() } }
    public var roughness: Float = 1 { didSet { changed() } }
    public var emissive = Vector3.zero { didSet { changed() } }
    public var aoUsesUV1 = false { didSet { changed() } }
    public var emissiveMap: Texture? { didSet { changed() } }
    public var aoMap: Texture? { didSet { changed() } }
}

/// Optional map is a 3 × 2 cube atlas, with radiance stored as log2(1 + RGB) / 3.
/// With no map, uses the unfiltered level of the renderer's environment.
public final class SkyMaterial: Material {
    public init() {
        super.init()
        side = .back
        depthWrite = false
    }
}

/// How the renderer maps scene colors into the display range. Choose .acesFilmic for
/// a filmic curve, .neutral for the Khronos PBR Neutral curve, or .none to skip tone mapping.
public enum ToneMapping: Sendable { case none, acesFilmic, neutral }
