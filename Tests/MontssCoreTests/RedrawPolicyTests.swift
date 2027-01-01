import Testing

@testable import MontssCore

private func state(
    _ cpu: Int,
    _ mem: Int,
    _ tier: AlertTier = .normal,
    pressure: Bool = true,
    network: NetworkSpeed? = nil
) -> DrawnState {
    DrawnState(cpuPercent: cpu, memUsedPercent: mem, tier: tier, hasPressure: pressure, network: network)
}

private func net(_ down: Double, _ up: Double) -> NetworkSpeed {
    NetworkSpeed(downloadBytesPerSecond: down, uploadBytesPerSecond: up)
}

struct RedrawPolicyTests {
    @Test func firstDraw() {
        #expect(shouldRedraw(last: nil, next: state(10, 50)))
    }

    @Test func smallJitterSkipped() {
        #expect(!shouldRedraw(last: state(10, 50), next: state(10, 50)))
        #expect(!shouldRedraw(last: state(10, 50), next: state(11, 49)))
        #expect(!shouldRedraw(last: state(10, 50), next: state(9, 51)))
    }

    @Test func moveOfTwoOrMoreRedraws() {
        #expect(shouldRedraw(last: state(10, 50), next: state(12, 50)))
        #expect(shouldRedraw(last: state(10, 50), next: state(8, 50)))
        #expect(shouldRedraw(last: state(10, 50), next: state(10, 52)))
        #expect(shouldRedraw(last: state(10, 50), next: state(10, 48)))
    }

    @Test func tierChangeRedraws() {
        #expect(shouldRedraw(last: state(10, 50, .normal), next: state(10, 50, .warning)))
        #expect(shouldRedraw(last: state(10, 50, .warning), next: state(10, 50, .critical)))
    }

    @Test func pressureAvailabilityChangeRedraws() {
        #expect(shouldRedraw(last: state(10, 50, pressure: true), next: state(10, 50, pressure: false)))
    }

    @Test func customMinDelta() {
        #expect(!shouldRedraw(last: state(10, 50), next: state(14, 50), minDelta: 5))
        #expect(shouldRedraw(last: state(10, 50), next: state(15, 50), minDelta: 5))
    }

    @Test func stateFromSnapshotRounds() {
        let s = SystemSnapshot(
            cpuPercent: 23.5,
            memUsedBytes: 0,
            memTotalBytes: 1,
            memUsedPercent: 70.4,
            pressurePercent: nil,
            pressureLevel: nil,
            network: net(5, 6)
        )
        #expect(DrawnState(s, tier: .warning) == state(24, 70, .warning, pressure: false, network: net(5, 6)))
    }

    @Test func networkChangeRedrawsOnlyWhenNoticeable() {
        func redraws(_ last: NetworkSpeed?, _ next: NetworkSpeed?) -> Bool {
            shouldRedraw(last: state(10, 50, network: last), next: state(10, 50, network: next))
        }
        #expect(redraws(nil, net(0, 0)))
        #expect(redraws(net(0, 0), nil))
        #expect(!redraws(net(2_000, 0), net(9_000, 5_000)))
        #expect(redraws(net(0, 0), net(10_000, 0)))
        #expect(redraws(net(0, 0), net(0, 10_000)))
        #expect(!redraws(net(5_000_000, 0), net(5_400_000, 0)))
        #expect(redraws(net(5_000_000, 0), net(0, 0)))
    }
}
