import Foundation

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

/// "CPU 23% · RAM 71%"; RAM is followed by " ?" when memory pressure is unknown.
public func menuBarText(_ s: SystemSnapshot) -> String {
    let pressureMark = s.pressurePercent == nil ? " ?" : ""
    return "CPU \(Int(s.cpuPercent.rounded()))% \u{00B7} RAM \(Int(s.memUsedPercent.rounded()))%\(pressureMark)"
}

/// "34 KB/s", "1.2 MB/s", "118 MB/s" (decimal units like Activity Monitor); "?" when unknown.
public func formatSpeed(_ bytesPerSecond: Double?) -> String {
    guard let bytesPerSecond else { return "?" }
    var value = bytesPerSecond / 1000
    var unit = "KB/s"
    for larger in ["MB/s", "GB/s"] where value >= 999.5 {
        value /= 1000
        unit = larger
    }
    let number = unit != "KB/s" && value < 9.95 ? String(format: "%.1f", value) : String(Int(value.rounded()))
    return "\(number) \(unit)"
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
    public var network: NetworkSpeed?

    public init(cpuPercent: Int, memUsedPercent: Int, tier: AlertTier, hasPressure: Bool, network: NetworkSpeed?) {
        self.cpuPercent = cpuPercent
        self.memUsedPercent = memUsedPercent
        self.tier = tier
        self.hasPressure = hasPressure
        self.network = network
    }

    public init(_ s: SystemSnapshot, tier: AlertTier) {
        self.init(
            cpuPercent: Int(s.cpuPercent.rounded()),
            memUsedPercent: Int(s.memUsedPercent.rounded()),
            tier: tier,
            hasPressure: s.pressurePercent != nil,
            network: s.network
        )
    }
}

/// Redraw on first draw, tier or availability change, when CPU/RAM moved by at least `minDelta` points, or when a
/// network speed moved noticeably.
public func shouldRedraw(last: DrawnState?, next: DrawnState, minDelta: Double = 2) -> Bool {
    guard let last else { return true }
    if last.tier != next.tier || last.hasPressure != next.hasPressure { return true }
    let cpuDelta = abs(Double(next.cpuPercent - last.cpuPercent))
    let memDelta = abs(Double(next.memUsedPercent - last.memUsedPercent))
    return cpuDelta >= minDelta || memDelta >= minDelta || networkMoved(from: last.network, to: next.network)
}

private func networkMoved(from last: NetworkSpeed?, to next: NetworkSpeed?) -> Bool {
    guard let last, let next else { return last != next }
    return speedMoved(from: last.downloadBytesPerSecond, to: next.downloadBytesPerSecond)
        || speedMoved(from: last.uploadBytesPerSecond, to: next.uploadBytesPerSecond)
}

/// At least 10 KB/s and 10 %: background chatter of a few KB/s would otherwise redraw on every sample.
private func speedMoved(from last: Double, to next: Double) -> Bool {
    abs(next - last) >= max(10_000, last * 0.1)
}
