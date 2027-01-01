public struct MontssSettings: Sendable, Equatable {
    public var pressureThresholdPercent: Double = 80
    /// Per-core scale, same as ProcessSample.cpuPercent.
    public var runawayCPUPercent: Double = 90
    public var runawayMinutes: Double = 5
    /// Warn when the screen gets locked while an app keeps it on.
    public var warnOnLock: Bool = true
    public var lockAlarmSound: Bool = true

    public init(
        pressureThresholdPercent: Double = 80, runawayCPUPercent: Double = 90, runawayMinutes: Double = 5,
        warnOnLock: Bool = true, lockAlarmSound: Bool = true
    ) {
        self.pressureThresholdPercent = pressureThresholdPercent
        self.runawayCPUPercent = runawayCPUPercent
        self.runawayMinutes = runawayMinutes
        self.warnOnLock = warnOnLock
        self.lockAlarmSound = lockAlarmSound
    }
}

public enum AlertTier: Sendable, Equatable {
    case normal, warning, critical
}

/// "CPU 23% · RAM 71%"
public func menuBarText(_ s: SystemSnapshot) -> String {
    "CPU \(Int(s.cpuPercent.rounded()))% \u{00B7} RAM \(Int(s.memUsedPercent.rounded()))%"
}

public func alertTier(_ s: SystemSnapshot, thresholdPercent: Double) -> AlertTier {
    if s.pressureLevel == .critical { return .critical }
    if let p = s.pressurePercent, p >= thresholdPercent { return .critical }
    if s.pressureLevel == .warning { return .warning }
    if let p = s.pressurePercent, p >= thresholdPercent - 10 { return .warning }
    return .normal
}

/// What the menu bar currently shows; used to skip redraws for small jitter (each redraw costs ~20 ms in AppKit).
public struct DrawnState: Sendable, Equatable {
    public var cpuPercent: Int
    public var memUsedPercent: Int
    public var tier: AlertTier
    public var hasPressure: Bool

    public init(cpuPercent: Int, memUsedPercent: Int, tier: AlertTier, hasPressure: Bool) {
        self.cpuPercent = cpuPercent
        self.memUsedPercent = memUsedPercent
        self.tier = tier
        self.hasPressure = hasPressure
    }

    public init(_ s: SystemSnapshot, tier: AlertTier) {
        self.init(
            cpuPercent: Int(s.cpuPercent.rounded()),
            memUsedPercent: Int(s.memUsedPercent.rounded()),
            tier: tier,
            hasPressure: s.pressurePercent != nil
        )
    }
}

/// Redraw on first draw, tier or pressure-availability change, or when CPU/RAM moved by at least `minDelta` points.
public func shouldRedraw(last: DrawnState?, next: DrawnState, minDelta: Double = 2) -> Bool {
    guard let last else { return true }
    if last.tier != next.tier || last.hasPressure != next.hasPressure { return true }
    let cpuDelta = abs(Double(next.cpuPercent - last.cpuPercent))
    let memDelta = abs(Double(next.memUsedPercent - last.memUsedPercent))
    return cpuDelta >= minDelta || memDelta >= minDelta
}
