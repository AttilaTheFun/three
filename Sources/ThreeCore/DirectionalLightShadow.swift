/// The orthographic region covered by a directional light. The camera's
/// position and orientation follow the light and its target each frame.
@MainActor public final class DirectionalLightShadow {
    public let camera = OrthographicCamera(left: -5, right: 5, top: 5, bottom: -5, near: 0.5, far: 500)
    /// Resolution of one side of the square depth map.
    public var mapSize = 512
    /// Additive offset in normalized shadow depth. Small negative values
    /// reduce self-shadowing on surfaces nearly parallel to the light.
    public var bias: Float = 0
    /// Offset the receiver along its surface normal, in world units.
    public var normalBias: Float = 0
}

/// Immutable shadow settings and light projection captured with a scene.
public struct DirectionalShadowSnapshot: Sendable {
    public let lightIndex: Int
    public let clip: Matrix4
    public let mapSize: Int
    public let bias, normalBias: Float

    @MainActor init(_ light: DirectionalLight, index: Int) throws {
        let shadow = light.shadow
        let camera = shadow.camera
        let target = light.target.matrixWorld.w.xyz
        let origin = light.matrixWorld.w.xyz
        guard origin != target, camera.parent == nil, camera.zoom > 0,
              camera.left < camera.right, camera.bottom < camera.top,
              camera.near >= 0, camera.near < camera.far,
              (1...8192).contains(shadow.mapSize),
              shadow.bias.isFinite, shadow.normalBias.isFinite else {
            throw SceneError.invalidShadow
        }
        camera.position = origin
        camera.lookAt(target)
        camera.updateMatrixWorld()
        guard let view = camera.matrixWorld.invertedAffine() else { throw SceneError.invalidShadow }
        let transform = camera.projectionMatrix * view
        for column in [transform.x, transform.y, transform.z, transform.w] {
            guard (0..<4).allSatisfy({ column[$0].isFinite }) else { throw SceneError.invalidShadow }
        }
        clip = transform
        lightIndex = index
        mapSize = shadow.mapSize
        bias = shadow.bias
        normalBias = shadow.normalBias
    }

    /// Independent of the viewing camera. An offscreen object can cast a
    /// shadow into the visible part of the scene.
    public func includes(_ packet: DrawPacket) -> Bool {
        packet.castShadow && packet.instances?.isEmpty != true &&
            Frustum(clip * packet.model).intersects(minimum: packet.minimum, maximum: packet.maximum)
    }
}
