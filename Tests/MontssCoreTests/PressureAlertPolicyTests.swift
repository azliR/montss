import Foundation
import Testing

@testable import MontssCore

struct PressureAlertPolicyTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    /// #expect cannot call mutating members directly.
    private func notify(_ policy: inout PressureAlertPolicy, _ tier: AlertTier, _ now: Date) -> Bool {
        policy.shouldNotify(tier: tier, now: now)
    }

    @Test func firstCriticalNotifies() {
        var policy = PressureAlertPolicy()
        #expect(notify(&policy, .critical, t0))
    }

    @Test func nonCriticalNeverNotifies() {
        var policy = PressureAlertPolicy()
        #expect(!notify(&policy, .normal, t0))
        #expect(!notify(&policy, .warning, t0 + 1))
    }

    @Test func stayingCriticalDoesNotRenotify() {
        var policy = PressureAlertPolicy(cooldown: 10)
        #expect(notify(&policy, .critical, t0))
        #expect(!notify(&policy, .critical, t0 + 5))
        #expect(!notify(&policy, .critical, t0 + 1_000))
    }

    @Test func reentryWithinCooldownSuppressed() {
        var policy = PressureAlertPolicy(cooldown: 600)
        #expect(!notify(&policy, .warning, t0))
        #expect(notify(&policy, .critical, t0 + 1))
        #expect(!notify(&policy, .warning, t0 + 100))
        #expect(!notify(&policy, .critical, t0 + 200))
    }

    @Test func reentryAtCooldownNotifies() {
        var policy = PressureAlertPolicy(cooldown: 600)
        #expect(notify(&policy, .critical, t0))
        #expect(!notify(&policy, .normal, t0 + 100))
        #expect(notify(&policy, .critical, t0 + 600))
    }

    @Test func suppressedEntryDoesNotRestartCooldown() {
        var policy = PressureAlertPolicy(cooldown: 600)
        #expect(notify(&policy, .critical, t0))
        #expect(!notify(&policy, .normal, t0 + 100))
        // Suppressed: if it set lastNotified, the next entry at t0+600 would also be suppressed.
        #expect(!notify(&policy, .critical, t0 + 500))
        #expect(!notify(&policy, .warning, t0 + 550))
        #expect(notify(&policy, .critical, t0 + 600))
    }
}
