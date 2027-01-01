import Darwin
import Foundation
import Testing

@testable import MontssCore

struct ProcessMathTests {
    private func row(
        pid: pid_t,
        name: String,
        uid: uid_t = 501,
        state: ProcessState = .running,
        cpu: Double? = nil,
        mem: UInt64? = nil
    ) -> ProcessSample {
        ProcessSample(
            pid: pid,
            ppid: 1,
            uid: uid,
            name: name,
            state: state,
            startTime: nil,
            cpuPercent: cpu,
            memoryBytes: mem
        )
    }

    @Test func cpuPercentNormal() {
        // 250 ms of CPU over 1 s of wall time.
        let value = processCPUPercent(
            previousCPUTimeNs: 1_000_000_000,
            currentCPUTimeNs: 1_250_000_000,
            wallDeltaNs: 1_000_000_000
        )
        #expect(value == 25)
    }

    @Test func cpuPercentZeroWallDelta() {
        #expect(processCPUPercent(previousCPUTimeNs: 0, currentCPUTimeNs: 100, wallDeltaNs: 0) == nil)
    }

    @Test func cpuPercentCurrentBelowPrevious() {
        #expect(processCPUPercent(previousCPUTimeNs: 200, currentCPUTimeNs: 100, wallDeltaNs: 1_000) == nil)
    }

    @Test func cpuPercentMulticoreNotClamped() {
        // 4 cores busy for the whole interval.
        let value = processCPUPercent(
            previousCPUTimeNs: 0,
            currentCPUTimeNs: 8_000_000_000,
            wallDeltaNs: 2_000_000_000
        )
        #expect(value == 400)
    }

    @Test func rankByNetworkListsActiveProcessesUnlessSearching() {
        func usage(_ down: Double, _ up: Double, _ total: UInt64) -> ProcessNetworkUsage {
            ProcessNetworkUsage(
                speed: NetworkSpeed(downloadBytesPerSecond: down, uploadBytesPerSecond: up),
                totalBytes: total
            )
        }
        let rows = (1...4).map { row(pid: $0, name: "app\($0)") }
        let network = [pid_t(1): usage(0, 0, 10), 2: usage(0, 0, 50), 3: usage(5, 10, 15)]
        #expect(rankProcesses(rows, sort: .network, query: "", limit: 10, network: network).map(\.pid) == [3, 2, 1])
        #expect(
            rankProcesses(rows, sort: .network, query: "app", limit: 10, network: network).map(\.pid) == [3, 2, 1, 4]
        )
    }

    @Test func rankByCPUNilLastAndTieBreak() {
        let rows = [
            row(pid: 10, name: "zeta", cpu: 5),
            row(pid: 11, name: "nilcpu", cpu: nil),
            row(pid: 12, name: "alpha", cpu: 5),
            row(pid: 13, name: "big", cpu: 150),
            row(pid: 9, name: "alpha", cpu: 5),
            row(pid: 14, name: "anil", cpu: nil),
        ]
        let ranked = rankProcesses(rows, sort: .cpu, query: "", limit: 10)
        #expect(ranked.map(\.pid) == [13, 9, 12, 10, 14, 11])
    }

    @Test func rankByMemory() {
        let rows = [
            row(pid: 1, name: "a", cpu: 99, mem: 100),
            row(pid: 2, name: "b", cpu: 1, mem: nil),
            row(pid: 3, name: "c", cpu: 0, mem: 3_000),
            row(pid: 4, name: "d", mem: 3_000),
        ]
        let ranked = rankProcesses(rows, sort: .memory, query: "", limit: 10)
        #expect(ranked.map(\.pid) == [3, 4, 1, 2])
    }

    @Test func queryByNameCaseInsensitive() {
        let rows = [
            row(pid: 1, name: "Safari", cpu: 1),
            row(pid: 2, name: "com.apple.WebKit", cpu: 2),
            row(pid: 3, name: "Finder", cpu: 3),
        ]
        #expect(rankProcesses(rows, sort: .cpu, query: "SAF", limit: 10).map(\.pid) == [1])
        #expect(rankProcesses(rows, sort: .cpu, query: "webkit", limit: 10).map(\.pid) == [2])
        #expect(rankProcesses(rows, sort: .cpu, query: "nomatch", limit: 10).isEmpty)
    }

    @Test func queryByExactPID() {
        let rows = [
            row(pid: 42, name: "one", cpu: 1),
            row(pid: 420, name: "two", cpu: 2),
            row(pid: 7, name: "has42inname", cpu: 3),
        ]
        // Exact pid match plus name substring; 420 is not an exact pid match.
        #expect(rankProcesses(rows, sort: .cpu, query: "42", limit: 10).map(\.pid) == [7, 42])
    }

    @Test func limit() {
        let rows = (1...20).map { row(pid: pid_t($0), name: "p\($0)", cpu: Double($0)) }
        let ranked = rankProcesses(rows, sort: .cpu, query: "", limit: 3)
        #expect(ranked.map(\.pid) == [20, 19, 18])
        #expect(rankProcesses(rows, sort: .cpu, query: "", limit: 0).isEmpty)
    }

    @Test func forceQuitRules() {
        let me: uid_t = 501
        let own: pid_t = 999
        #expect(canForceQuit(row(pid: 500, name: "mine"), currentUID: me, ownPID: own))
        #expect(!canForceQuit(row(pid: 500, name: "root", uid: 0), currentUID: me, ownPID: own))
        #expect(!canForceQuit(row(pid: 1, name: "launchd", uid: me), currentUID: me, ownPID: own))
        #expect(!canForceQuit(row(pid: 0, name: "kernel_task", uid: me), currentUID: me, ownPID: own))
        #expect(!canForceQuit(row(pid: own, name: "Montss"), currentUID: me, ownPID: own))
        #expect(!canForceQuit(row(pid: 500, name: "zombie", state: .zombie), currentUID: me, ownPID: own))
    }

    @Test func stateMapping() {
        #expect(processState(fromKernel: 1) == .idle)
        #expect(processState(fromKernel: 2) == .running)
        #expect(processState(fromKernel: 3) == .sleeping)
        #expect(processState(fromKernel: 4) == .stopped)
        #expect(processState(fromKernel: 5) == .zombie)
        #expect(processState(fromKernel: 0) == .unknown)
        #expect(processState(fromKernel: 6) == .unknown)
    }
}
