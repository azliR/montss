import Darwin

public struct ProcessNetworkUsage: Equatable, Sendable {
    public var speed: NetworkSpeed
    /// Received plus sent since measuring started.
    public var totalBytes: UInt64

    public init(speed: NetworkSpeed, totalBytes: UInt64) {
        self.speed = speed
        self.totalBytes = totalBytes
    }
}

/// Turns cumulative per-connection counters into per-process speeds.
struct ProcessNetworkLedger<Source: Hashable> {
    private var counters: [Source: InterfaceBytes] = [:]
    private var sweepBytes: [pid_t: InterfaceBytes] = [:]
    private var totals: [pid_t: UInt64] = [:]
    private var lastSweepNs: UInt64?

    /// Connections already open before the first sweep only set a baseline; later ones count from zero.
    /// Pid 0 means the owner is unknown (yet): kept as a baseline if it predates the first sweep, else ignored.
    mutating func update(source: Source, pid: pid_t, bytes: InterfaceBytes) {
        if pid == 0, lastSweepNs != nil { return }
        let previous = counters.updateValue(bytes, forKey: source)
        guard lastSweepNs != nil else { return }
        let base = previous ?? InterfaceBytes(received: 0, sent: 0)
        guard bytes.received >= base.received, bytes.sent >= base.sent else { return }
        let received = bytes.received - base.received
        let sent = bytes.sent - base.sent
        guard received > 0 || sent > 0 else { return }
        sweepBytes[pid, default: InterfaceBytes(received: 0, sent: 0)].received += received
        sweepBytes[pid, default: InterfaceBytes(received: 0, sent: 0)].sent += sent
        totals[pid, default: 0] += received + sent
    }

    mutating func remove(source: Source) {
        counters[source] = nil
    }

    /// Every process with traffic since the first sweep; nil on the first sweep (no baseline yet).
    mutating func finishSweep(nowNs: UInt64) -> [pid_t: ProcessNetworkUsage]? {
        defer {
            lastSweepNs = nowNs
            sweepBytes = [:]
        }
        guard let lastSweepNs, nowNs > lastSweepNs else { return nil }
        let seconds = Double(nowNs - lastSweepNs) / 1_000_000_000
        var result: [pid_t: ProcessNetworkUsage] = [:]
        for (pid, total) in totals {
            let bytes = sweepBytes[pid] ?? InterfaceBytes(received: 0, sent: 0)
            result[pid] = ProcessNetworkUsage(
                speed: NetworkSpeed(
                    downloadBytesPerSecond: Double(bytes.received) / seconds,
                    uploadBytesPerSecond: Double(bytes.sent) / seconds
                ),
                totalBytes: total
            )
        }
        return result
    }
}
