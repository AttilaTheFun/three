import Testing
@testable import Gallery

@Test @MainActor func frameSubmissionIntervals() throws {
    let meter = FrameMeter()
    var t = 0.0
    meter.submit(at: t, draws: 2, width: 800, height: 600)
    #expect(meter.read() == nil)
    for i in 0..<20 {
        t += i < 18 ? 0.01 : 0.02
        meter.submit(at: t, draws: 2, width: 800, height: 600)
    }
    let reading = try #require(meter.read())
    #expect(reading.fps == 91)
    #expect(abs(reading.medianMS - 10) < 0.001 && abs(reading.p95MS - 20) < 0.001)
    #expect(reading.width == 800 && reading.height == 600 && reading.draws == 2)
    #expect(meter.read() == nil)
    meter.submit(at: t + 0.02, draws: 2, width: 800, height: 600)
    let next = try #require(meter.read())
    #expect(next.fps == 50)
    meter.submit(at: t + 3, draws: 2, width: 800, height: 600)
    #expect(meter.read() == nil)
    meter.submit(at: t + 3.1, draws: 2, width: 800, height: 600)
    meter.submit(at: t + 3.2, draws: 2, width: 600, height: 800)
    #expect(meter.read() == nil)
}
