/// Membership in up to 32 channels. Objects, cameras and raycasters start
/// on layer 0. Channel numbers wrap at 32 as in three.js.
public struct Layers: Sendable, Equatable {
    public var mask: UInt32

    public init(mask: UInt32 = 1) { self.mask = mask }

    /// Replace the current membership with a single layer.
    public mutating func set(_ channel: Int) { mask = 1 &<< channel }
    public mutating func enable(_ channel: Int) { mask |= 1 &<< channel }
    public mutating func enableAll() { mask = .max }
    public mutating func toggle(_ channel: Int) { mask ^= 1 &<< channel }
    public mutating func disable(_ channel: Int) { mask &= ~(1 &<< channel) }
    public mutating func disableAll() { mask = 0 }

    /// True if both sets have at least one layer in common.
    public func test(_ other: Layers) -> Bool { mask & other.mask != 0 }
    public func isEnabled(_ channel: Int) -> Bool { mask & (1 &<< channel) != 0 }
}
