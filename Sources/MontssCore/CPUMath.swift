/// Cumulative per-core CPU tick counters as reported by `host_processor_info`.
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

/// Overall CPU usage (0...100) between two per-core tick samples.
/// Returns 0 when the core counts differ or no ticks elapsed. Counter wrap is handled with wrapping subtraction.
public func cpuUsagePercent(previous: [CPUTicks], current: [CPUTicks]) -> Double {
    guard previous.count == current.count, !current.isEmpty else { return 0 }
    var busy: UInt64 = 0
    var total: UInt64 = 0
    for (p, c) in zip(previous, current) {
        let user = c.user &- p.user
        let system = c.system &- p.system
        let nice = c.nice &- p.nice
        let idle = c.idle &- p.idle
        let coreBusy = user &+ system &+ nice
        busy &+= coreBusy
        total &+= coreBusy &+ idle
    }
    guard total > 0 else { return 0 }
    let percent = Double(busy) / Double(total) * 100
    return min(max(percent, 0), 100)
}
