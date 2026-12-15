import Foundation

/// Rate-limits memory-pressure notifications: one per entry into `.critical`, at most one per cooldown.
public struct PressureAlertPolicy: Sendable {
    public let cooldown: TimeInterval
    private var lastTier: AlertTier?
    private var lastNotified: Date?

    public init(cooldown: TimeInterval = 600) {
        self.cooldown = cooldown
    }

    /// True only on a transition into `.critical` (the first call counts) when no notification was sent
    /// within `cooldown`. Staying critical never re-notifies; a suppressed entry does not restart the cooldown.
    public mutating func shouldNotify(tier: AlertTier, now: Date) -> Bool {
        let entered = tier == .critical && lastTier != .critical
        lastTier = tier
        guard entered else { return false }
        if let lastNotified, now.timeIntervalSince(lastNotified) < cooldown { return false }
        lastNotified = now
        return true
    }
}
