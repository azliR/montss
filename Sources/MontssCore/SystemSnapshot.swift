public enum PressureLevel: Sendable {
    case normal, warning, critical
}

public struct SystemSnapshot: Sendable, Equatable {
    public var cpuPercent: Double
    public var memUsedBytes: UInt64
    public var memTotalBytes: UInt64
    /// used / total * 100
    public var memUsedPercent: Double
    /// 100 - kern.memorystatus_level; nil when the sysctl failed.
    public var pressurePercent: Double?
    /// From kern.memorystatus_vm_pressure_level; nil when the sysctl failed or returned an unknown value.
    public var pressureLevel: PressureLevel?

    public init(
        cpuPercent: Double,
        memUsedBytes: UInt64,
        memTotalBytes: UInt64,
        memUsedPercent: Double,
        pressurePercent: Double?,
        pressureLevel: PressureLevel?
    ) {
        self.cpuPercent = cpuPercent
        self.memUsedBytes = memUsedBytes
        self.memTotalBytes = memTotalBytes
        self.memUsedPercent = memUsedPercent
        self.pressurePercent = pressurePercent
        self.pressureLevel = pressureLevel
    }
}
