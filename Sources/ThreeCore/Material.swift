public enum ColorSpace: Sendable { case sRGB, linear }
public enum AlphaMode: Sendable, Equatable { case opaque, mask(cutoff: Float), blend }
public enum Side: Sendable { case front, back, double }

public final class Texture: Asset {
    public let width, height: Int
    public private(set) var rgba: [UInt8]
    public var colorSpace: ColorSpace { didSet { changed() } }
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
        try! Texture(width: width, height: height, rgba: rgba, colorSpace: colorSpace, flipY: flipY)
    }
}

public class Material: Asset {
    public var color: Vector3 { didSet { changed() } }
    public var map: Texture? { didSet { changed() } }
    public var alphaMode: AlphaMode = .opaque { didSet { changed() } }
    public var opacity: Float = 1 { didSet { changed() } }
    public var side: Side = .front { didSet { changed() } }
    public var depthWrite: Bool? { didSet { changed() } }

    public init(color: Vector3 = [1, 1, 1], map: Texture? = nil) {
        self.color = color
        self.map = map
    }

    public func clone() -> Material {
        let copy: Material = self is MeshLambertMaterial ? MeshLambertMaterial(color: color, map: map) : MeshBasicMaterial(color: color, map: map)
        copy.alphaMode = alphaMode
        copy.opacity = opacity
        copy.side = side
        copy.depthWrite = depthWrite
        return copy
    }
}

public final class MeshBasicMaterial: Material {}
public final class MeshLambertMaterial: Material {}

public class Mesh: Object3D {
    public var geometry: Geometry
    public var material: Material

    public init(geometry: Geometry, material: Material) {
        self.geometry = geometry
        self.material = material
        super.init()
    }
}
