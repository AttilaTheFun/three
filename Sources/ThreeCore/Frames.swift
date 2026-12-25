/// A lease is handed to the GPU exactly once. A throw before submission
/// returns the slot synchronously, including on a failed encoder creation.
@MainActor
public final class FramePool {
    private var available: [Int] = [2, 1, 0]
    private var occupied: Set<Int> = []
    private var waiters: [CheckedContinuation<Int, Never>] = []

    public init() {}
    public var inFlight: Int { occupied.count }

    @discardableResult
    public func interactive(_ body: (consuming FrameLease) throws -> Void) throws -> Bool {
        guard let slot = available.popLast() else { return false }
        try perform(slot, body)
        return true
    }

    public func capture(_ body: (consuming FrameLease) throws -> Void) async throws {
        let slot: Int
        if let ready = available.popLast() {
            slot = ready
        } else {
            slot = await withCheckedContinuation { waiters.append($0) }
        }
        try perform(slot) { lease in
            try Task.checkCancellation()
            try body(consume lease)
        }
    }

    private func perform(_ slot: Int, _ body: (consuming FrameLease) throws -> Void) throws {
        occupied.insert(slot)
        let state = FrameState(owner: self, slot: slot)
        defer { if !state.submitted { state.complete() } }
        try body(FrameLease(state: state))
    }

    fileprivate func release(_ slot: Int) {
        guard occupied.remove(slot) != nil else { return }
        if waiters.isEmpty { available.append(slot) }
        else { waiters.removeFirst().resume(returning: slot) }
    }
}

@MainActor
private final class FrameState {
    let owner: FramePool
    let slot: Int
    var submitted = false
    private var completed = false

    init(owner: FramePool, slot: Int) {
        self.owner = owner
        self.slot = slot
    }

    func complete() {
        guard !completed else { return }
        completed = true
        owner.release(slot)
    }
}

@MainActor
public struct FrameLease: ~Copyable {
    private let state: FrameState
    fileprivate init(state: FrameState) { self.state = state }
    public var slot: Int { state.slot }

    public consuming func submit(_ register: (@escaping @MainActor @Sendable () -> Void) -> Void) {
        let pending = state
        pending.submitted = true
        register { pending.complete() }
    }
}
