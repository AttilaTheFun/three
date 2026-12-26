public class Light: Object3D {
    public var color: Vector3
    public var intensity: Float

    public init(color: Vector3 = [1, 1, 1], intensity: Float = 1) {
        self.color = color
        self.intensity = intensity
        super.init()
    }
}

public final class AmbientLight: Light {}

public final class DirectionalLight: Light {
    public var target = Object3D()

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

    @MainActor mutating func add(_ light: Light) {
        let energy = light.color * light.intensity
        if let sun = light as? DirectionalLight {
            directionalCount += 1
            sun.target.updateMatrixWorld()
            let direction = normalized(sun.matrixWorld.w.xyz - sun.target.matrixWorld.w.xyz)
            let value = Sun(direction: direction, irradiance: energy)
            switch directionalCount {
            case 1: first = value
            case 2: second = value
            case 3: third = value
            default: break
            }
        } else if light is AmbientLight {
            ambient += energy
        }
    }
}
