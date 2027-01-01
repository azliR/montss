import Darwin
import Foundation
import Testing

@testable import MontssCore

private func bytes(_ received: UInt64, _ sent: UInt64) -> InterfaceBytes {
    InterfaceBytes(received: received, sent: sent)
}

struct ProcessNetworkTests {
    @Test func existingConnectionsAreBaselineAndNewOnesCountFromZero() {
        var ledger = ProcessNetworkLedger<Int>()
        ledger.update(source: 1, pid: 10, bytes: bytes(1_000_000, 1_000_000))
        let first = ledger.finishSweep(nowNs: 1_000_000_000)
        #expect(first == nil)

        ledger.update(source: 1, pid: 10, bytes: bytes(1_004_000, 1_000_200))
        ledger.update(source: 2, pid: 10, bytes: bytes(2_000, 0))
        // Opened and closed between two sweeps.
        ledger.update(source: 3, pid: 20, bytes: bytes(600, 400))
        ledger.remove(source: 3)
        let second = ledger.finishSweep(nowNs: 3_000_000_000)
        #expect(
            second == [
                10: ProcessNetworkUsage(
                    speed: NetworkSpeed(downloadBytesPerSecond: 3_000, uploadBytesPerSecond: 100),
                    totalBytes: 6_200
                ),
                20: ProcessNetworkUsage(
                    speed: NetworkSpeed(downloadBytesPerSecond: 300, uploadBytesPerSecond: 200),
                    totalBytes: 1_000
                ),
            ]
        )

        // Idle processes stay listed with zero speed.
        let third = ledger.finishSweep(nowNs: 5_000_000_000)
        #expect(third?[20]?.speed == NetworkSpeed(downloadBytesPerSecond: 0, uploadBytesPerSecond: 0))
        #expect(third?[20]?.totalBytes == 1_000)
    }

    @Test func connectionsWithoutOwnerAreNotCountedUntilKnown() {
        var ledger = ProcessNetworkLedger<Int>()
        ledger.update(source: 1, pid: 0, bytes: bytes(1_000_000, 0))
        _ = ledger.finishSweep(nowNs: 1_000_000_000)
        ledger.update(source: 1, pid: 10, bytes: bytes(1_000_500, 0))
        ledger.update(source: 2, pid: 0, bytes: bytes(300, 0))
        ledger.update(source: 2, pid: 20, bytes: bytes(400, 0))
        let usage = ledger.finishSweep(nowNs: 2_000_000_000)
        #expect(usage?.mapValues(\.totalBytes) == [10: 500, 20: 400])
    }

    @Test func readerDeliversBaselineThenUsage() async {
        let queue = DispatchQueue(label: "test.network")
        let reader = ProcessNetworkReader(queue: queue)
        func sample() async -> ProcessNetworkState {
            await withCheckedContinuation { continuation in
                queue.async { reader.sample { continuation.resume(returning: $0) } }
            }
        }
        #expect(await sample() == .measuring)
        let second = await sample()
        guard case .ready = second else {
            Issue.record("expected usage, got \(second)")
            return
        }
        queue.async { reader.stop() }
    }
}
