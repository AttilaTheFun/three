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
    public private(set) var direction = Vector3.zero
    public private(set) var irradiance = Vector3.zero
    public private(set) var directionalCount = 0

    @MainActor mutating func add(_ light: Light) {
        let energy = light.color * light.intensity
        if let sun = light as? DirectionalLight {
            directionalCount += 1
            sun.target.updateMatrixWorld()
            direction = normalized(sun.matrixWorld.w.xyz - sun.target.matrixWorld.w.xyz)
            irradiance = energy
        } else if light is AmbientLight {
            ambient += energy
        }
    }
}
