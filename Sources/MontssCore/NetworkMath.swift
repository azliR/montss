/// Cumulative byte counters of one network interface.
public struct InterfaceBytes: Equatable, Sendable {
    public var received: UInt64
    public var sent: UInt64

    public init(received: UInt64, sent: UInt64) {
        self.received = received
        self.sent = sent
    }
}

public struct NetworkSpeed: Equatable, Sendable {
    public var downloadBytesPerSecond: Double
    public var uploadBytesPerSecond: Double

    public init(downloadBytesPerSecond: Double, uploadBytesPerSecond: Double) {
        self.downloadBytesPerSecond = downloadBytesPerSecond
        self.uploadBytesPerSecond = uploadBytesPerSecond
    }
}

/// Combined speed between two samples keyed by interface name; nil when no time elapsed.
/// Interfaces that just appeared, or whose counters went backwards (re-plugged adapter), have no usable
/// baseline and are left out until the next sample.
public func networkSpeed(
    previous: [String: InterfaceBytes],
    current: [String: InterfaceBytes],
    elapsedNs: UInt64
) -> NetworkSpeed? {
    guard elapsedNs > 0 else { return nil }
    var received: UInt64 = 0
    var sent: UInt64 = 0
    for (name, now) in current {
        guard let before = previous[name], now.received >= before.received, now.sent >= before.sent else { continue }
        received += now.received - before.received
        sent += now.sent - before.sent
    }
    let seconds = Double(elapsedNs) / 1_000_000_000
    return NetworkSpeed(
        downloadBytesPerSecond: Double(received) / seconds,
        uploadBytesPerSecond: Double(sent) / seconds
    )
}
