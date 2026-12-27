public class Light: Object3D {
    public var color: Vector3
    public var intensity: Float

    public init(color: Vector3 = [1, 1, 1], intensity: Float = 1) {
        self.color = color
        self.intensity = intensity
        super.init()
    }
}

/// Adds light from every direction. Add AmbientLight(intensity: 0.3) to a scene to soften the
/// dark side of meshes that use MeshLambertMaterial.
public final class AmbientLight: Light {}

/// Omnidirectional light at the object's world position. Distance zero
/// means no cutoff. Decay two gives inverse-square falloff.
public final class PointLight: Light {
    public var distance: Float
    public var decay: Float

    public init(color: Vector3 = [1, 1, 1], intensity: Float = 1, distance: Float = 0, decay: Float = 2) {
        self.distance = distance
        self.decay = decay
        super.init(color: color, intensity: intensity)
    }
}

/// Casts parallel light from its position toward its target. Move the light or its target to
/// change the direction. Adjust intensity to change the brightness.
public final class DirectionalLight: Light {
    public var target = Object3D()
    /// Opt in to one shadow-casting directional light per scene.
    public var castShadow = false
    public private(set) lazy var shadow = DirectionalLightShadow()

    public override init(color: Vector3 = [1, 1, 1], intensity: Float = 1) {
        super.init(color: color, intensity: intensity)
        position.y = 1
    }
}

public struct Lighting: Sendable {
    public private(set) var ambient = Vector3.zero
    public struct Sun: Sendable {
        public let direction, irradiance: Vector3
        static let dark = Self(direction: .zero, irradiance: .zero)
    }
    public private(set) var first = Sun.dark
    public private(set) var second = Sun.dark
    public private(set) var third = Sun.dark
    public private(set) var directionalCount = 0

    public struct Point: Sendable {
        public let position, intensity: Vector3
        public let distance, decay: Float
    }
    public private(set) var points: [Point] = []

    public private(set) var shadow: DirectionalShadowSnapshot?

    @MainActor mutating func add(_ light: Light) throws {
        let energy = light.color * light.intensity
        if let sun = light as? DirectionalLight {
            directionalCount += 1
            sun.target.updateMatrixWorld()
            if sun.castShadow {
                guard shadow == nil, directionalCount <= 3 else { throw SceneError.invalidShadow }
                shadow = try DirectionalShadowSnapshot(sun, index: directionalCount - 1)
            }
            let direction = normalized(sun.matrixWorld.w.xyz - sun.target.matrixWorld.w.xyz)
            let value = Sun(direction: direction, irradiance: energy)
            switch directionalCount {
            case 1: first = value
            case 2: second = value
            case 3: third = value
            default: break
            }
        } else if let point = light as? PointLight {
            points.append(Point(position: point.matrixWorld.w.xyz, intensity: energy,
                                distance: max(point.distance, 0), decay: max(point.decay, 0)))
        } else if light is AmbientLight {
            ambient += energy
        }
    }
}
