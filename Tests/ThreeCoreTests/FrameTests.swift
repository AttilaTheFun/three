import Testing
import ThreeCore

@Test @MainActor func frameLifecycle() throws {
    enum Failure: Error { case encoding }
    let pool = FramePool()
    try pool.interactive { _ in }
    #expect(pool.inFlight == 0)
    do {
        try pool.interactive { _ in throw Failure.encoding }
    } catch Failure.encoding {}
    #expect(pool.inFlight == 0)
    try pool.interactive { (lease: consuming FrameLease) in lease.submit { $0() } }
    #expect(pool.inFlight == 0)
    var delayed = [@MainActor @Sendable () -> Void]()
    for _ in 0..<3 {
        try pool.interactive { (lease: consuming FrameLease) in
            lease.submit { delayed.append($0) }
        }
    }
    #expect(pool.inFlight == 3)
    let accepted = try pool.interactive { _ in Issue.record("Overwrote an in-flight frame") }
    #expect(!accepted)
    delayed[1]()
    try pool.interactive { (lease: consuming FrameLease) in
        #expect(lease.slot == 1)
        lease.submit { delayed.append($0) }
    }
    delayed[1]()
    #expect(pool.inFlight == 3)
    for retire in delayed { retire() }
    #expect(pool.inFlight == 0)
}

@Test @MainActor func captureWaitsForCompletion() async throws {
    let pool = FramePool()
    var delayed = [@MainActor @Sendable () -> Void]()
    for _ in 0..<3 {
        try pool.interactive { (lease: consuming FrameLease) in
            lease.submit { delayed.append($0) }
        }
    }
    var acquired: Int?
    let waiting = Task { @MainActor in
        try await pool.capture { lease in acquired = lease.slot }
    }
    await Task.yield()
    #expect(acquired == nil)
    delayed[2]()
    try await waiting.value
    #expect(acquired == 2)
    for retire in delayed { retire() }
    #expect(pool.inFlight == 0)
}
