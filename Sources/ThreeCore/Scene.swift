import Foundation

/// A node with a transform relative to its parent. Changing the parent also
/// changes how the local transform maps into world space.
@MainActor
open class Object3D {
    private static var nextID: UInt64 = 0
    public let id: UInt64
    public var name = ""
    public var visible = true
    public var layers = Layers()
    public var renderOrder = 0
    public private(set) weak var parent: Object3D?
    public private(set) var children: [Object3D] = []

    public var position = Vector3.zero { didSet { localRevision &+= 1 } }
    public var scale = Vector3(repeating: 1) { didSet { localRevision &+= 1 } }
    private var angles = Euler()
    private var orientation = Quaternion()
    public var rotation: Euler {
        get { angles }
        set {
            angles = newValue
            orientation = Quaternion(newValue)
            localRevision &+= 1
        }
    }
    public var quaternion: Quaternion {
        get { orientation }
        set {
            orientation = newValue
            angles = Euler(newValue, order: angles.order)
            localRevision &+= 1
        }
    }

    private var localRevision: UInt64 = 1
    private var appliedLocal: UInt64 = 0
    private var appliedParent: UInt64?
    private var appliedParentRevision: UInt64 = 0
    public private(set) var worldRevision: UInt64 = 0
    public private(set) var matrix = Matrix4()
    public private(set) var matrixWorld = Matrix4()

    public init() {
        id = Object3D.nextID
        Object3D.nextID &+= 1
    }

    /// Moves the child from its current parent to this node. Returns false
    /// without changing either hierarchy if the operation would create a cycle.
    @discardableResult
    public func add(_ child: Object3D) -> Bool {
        var ancestor: Object3D? = self
        while let node = ancestor {
            guard node !== child else { return false }
            ancestor = node.parent
        }
        child.removeFromParent()
        children.append(child)
        child.parent = self
        return true
    }

    public func remove(_ child: Object3D) {
        guard child.parent === self else { return }
        children.removeAll { $0 === child }
        child.parent = nil
    }

    public func removeFromParent() { parent?.remove(self) }

    public func updateMatrixWorld() {
        updateAncestors()
        for child in children { child.updateSubtree() }
    }

    private func updateAncestors() {
        parent?.updateAncestors()
        resolve()
    }

    private func updateSubtree() {
        resolve()
        for child in children { child.updateSubtree() }
    }

    private func resolve() {
        let parentRevision = parent?.worldRevision ?? 0
        guard appliedLocal != localRevision || appliedParent != parent?.id ||
              appliedParentRevision != parentRevision else { return }
        if appliedLocal != localRevision {
            matrix = Matrix4(position: position, quaternion: orientation, scale: scale)
            appliedLocal = localRevision
        }
        matrixWorld = parent.map { $0.matrixWorld * matrix } ?? matrix
        appliedParent = parent?.id
        appliedParentRevision = parentRevision
        worldRevision &+= 1
    }
}

/// The root of the hierarchy passed to a renderer. Use add(_:) to attach objects and lights.
public final class Scene: Object3D {}

/// A node that lets you transform several objects together.
public final class Group: Object3D {}

/// The base scene node for a viewpoint. Use PerspectiveCamera for depth and foreshortening or
/// OrthographicCamera to keep the scale constant at every distance.
@MainActor
public class Camera: Object3D {
    fileprivate var cachedProjection: Matrix4?
    fileprivate func projection() -> Matrix4 { Matrix4() }

    public var projectionMatrix: Matrix4 {
        if let cachedProjection { return cachedProjection }
        let result = projection()
        cachedProjection = result
        return result
    }

    public func updateProjectionMatrix() { cachedProjection = projection() }
}

/// A camera that makes distant objects appear smaller.
public final class PerspectiveCamera: Camera {
    /// Vertical field of view in degrees before applying zoom.
    public var fov: Float { didSet { cachedProjection = nil } }
    /// Render target width divided by height. Update this value when the target resizes.
    public var aspect: Float { didSet { cachedProjection = nil } }
    public var near: Float { didSet { cachedProjection = nil } }
    public var far: Float { didSet { cachedProjection = nil } }
    public var zoom: Float = 1 { didSet { cachedProjection = nil } }

    public init(fov: Float = 50, aspect: Float = 1, near: Float = 0.1, far: Float = 2000) {
        self.fov = fov
        self.aspect = aspect
        self.near = near
        self.far = far
        super.init()
    }

    override func projection() -> Matrix4 {
        let top = near * tan(fov * .pi / 360) / zoom
        return .perspective(left: -top * aspect, right: top * aspect,
                            bottom: -top, top: top, near: near, far: far)
    }
}

/// A camera whose projected scale is independent of distance.
public final class OrthographicCamera: Camera {
    public var left: Float { didSet { cachedProjection = nil } }
    public var right: Float { didSet { cachedProjection = nil } }
    public var top: Float { didSet { cachedProjection = nil } }
    public var bottom: Float { didSet { cachedProjection = nil } }
    public var near: Float { didSet { cachedProjection = nil } }
    public var far: Float { didSet { cachedProjection = nil } }
    public var zoom: Float = 1 { didSet { cachedProjection = nil } }

    public init(left: Float = -1, right: Float = 1, top: Float = 1, bottom: Float = -1,
                near: Float = 0.1, far: Float = 2000) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
        self.near = near
        self.far = far
        super.init()
    }

    override func projection() -> Matrix4 {
        let x = (left + right) / 2, y = (top + bottom) / 2
        let dx = (right - left) / (2 * zoom), dy = (top - bottom) / (2 * zoom)
        return .orthographic(left: x - dx, right: x + dx, bottom: y - dy, top: y + dy, near: near, far: far)
    }
}

extension Object3D {
    /// Aim the local +Z axis toward a point in world space. Cameras and
    /// lights face down their local -Z axis, matching three.js.
    public func lookAt(_ target: Vector3, up: Vector3 = [0, 1, 0]) {
        updateMatrixWorld()
        let transform = parent?.matrixWorld.invertedAffine() ?? Matrix4()
        let direction = target - matrixWorld.w.xyz
        let axis = self is Camera || self is Light ? -direction : direction
        let z = normalized((transform * SIMD4(axis, 0)).xyz)
        guard z != .zero else { return }
        var x = normalized(cross((transform * SIMD4(up, 0)).xyz, z))
        if x == .zero { x = normalized(cross(abs(z.x) > 0.9 ? [0, 1, 0] : [1, 0, 0], z)) }
        let y = cross(z, x)
        quaternion = Quaternion(rotationMatrix: Matrix4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0)))
    }
}
