import Testing

@testable import MontssCore

struct CPUMathTests {
    @Test func normalUsage() {
        let prev = [
            CPUTicks(user: 100, system: 50, idle: 800, nice: 0), CPUTicks(user: 0, system: 0, idle: 0, nice: 0),
        ]
        let cur = [
            CPUTicks(user: 130, system: 60, idle: 860, nice: 10), CPUTicks(user: 50, system: 0, idle: 50, nice: 0),
        ]
        // busy = 30+10+10 + 50 = 100, total = 100 + 60 + 50 = 210
        #expect(abs(cpuUsagePercent(previous: prev, current: cur) - 100.0 / 210.0 * 100) < 1e-9)
    }

    @Test func idleOnly() {
        let prev = [CPUTicks(user: 10, system: 10, idle: 10, nice: 0)]
        let cur = [CPUTicks(user: 10, system: 10, idle: 110, nice: 0)]
        #expect(cpuUsagePercent(previous: prev, current: cur) == 0)
    }

    @Test func fullyBusy() {
        let prev = [CPUTicks(user: 0, system: 0, idle: 0, nice: 0)]
        let cur = [CPUTicks(user: 70, system: 30, idle: 0, nice: 0)]
        #expect(cpuUsagePercent(previous: prev, current: cur) == 100)
    }

    @Test func zeroDelta() {
        let t = [CPUTicks(user: 5, system: 5, idle: 5, nice: 5)]
        #expect(cpuUsagePercent(previous: t, current: t) == 0)
    }

    @Test func mismatchedCoreCount() {
        let prev = [CPUTicks(user: 0, system: 0, idle: 0, nice: 0)]
        let cur = [CPUTicks(user: 10, system: 0, idle: 0, nice: 0), CPUTicks(user: 10, system: 0, idle: 0, nice: 0)]
        #expect(cpuUsagePercent(previous: prev, current: cur) == 0)
        #expect(cpuUsagePercent(previous: [], current: []) == 0)
    }

    @Test func counterWrap() {
        // 32-bit kernel counters wrapping past UInt32.max, widened to UInt64 by the sampler.
        let prev = [CPUTicks(user: UInt64(UInt32.max) - 9, system: 0, idle: 0, nice: 0)]
        let cur = [CPUTicks(user: UInt64(UInt32.max) + 41, system: 0, idle: 50, nice: 0)]
        #expect(cpuUsagePercent(previous: prev, current: cur) == 50)
        // Raw wrap (current < previous) must not trap and stays clamped.
        let wrapped = [CPUTicks(user: 5, system: 0, idle: 5, nice: 0)]
        let before = [CPUTicks(user: 10, system: 0, idle: 0, nice: 0)]
        let value = cpuUsagePercent(previous: before, current: wrapped)
        #expect(value >= 0 && value <= 100)
    }
}
