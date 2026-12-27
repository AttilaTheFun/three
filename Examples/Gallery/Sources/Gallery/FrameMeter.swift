/// Measures successful submissions. A slow GPU that exhausts the frame pool
/// leaves a longer interval between samples. No extra GPU work is encoded.
@MainActor final class FrameMeter {
    struct Reading {
        let fps: Int
        let medianMS: Double
        let p95MS: Double
        let draws: Int
        let width: Int
        let height: Int
    }

    private var last: Double?
    private var intervals = [Double]()
    private var draws = 0
    private var width = 0
    private var height = 0

    func submit(at time: Double, draws: Int, width: Int, height: Int) {
        defer { last = time }
        self.draws = draws
        if width != self.width || height != self.height {
            self.width = width
            self.height = height
            intervals.removeAll(keepingCapacity: true)
            return
        }
        guard let last, time > last else { return }
        // Discard gaps while the scene was suspended or the tab hidden.
        guard time - last < 2 else {
            intervals.removeAll(keepingCapacity: true)
            return
        }
        intervals.append(time - last)
    }

    func read() -> Reading? {
        guard !intervals.isEmpty else { return nil }
        let ordered = intervals.sorted()
        intervals.removeAll(keepingCapacity: true)
        return Reading(fps: Int((Double(ordered.count) / ordered.reduce(0, +)).rounded()),
                       medianMS: ordered[(ordered.count - 1) / 2] * 1000,
                       p95MS: ordered[(95 * ordered.count - 1) / 100] * 1000,
                       draws: draws, width: width, height: height)
    }
}
