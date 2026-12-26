/// Matches MathUtils.seededRandom(seed) followed by calls without a seed.
/// Each demo owns its sequence so navigation doesn't change the initial pose.
final class GalleryRandom {
    private var state: UInt32

    init(seed: UInt32) {
        state = seed
        _ = next()
    }

    func next() -> Double {
        state &+= 0x6D2B79F5
        var t = (state ^ (state >> 15)) &* (state | 1)
        t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
        return Double(t ^ (t >> 14)) / 4294967296
    }
}
