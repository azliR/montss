import Darwin
import Foundation
import Testing

@testable import MontssCore

struct RunawayDetectorTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let start = Date(timeIntervalSince1970: 500)

    private func row(
        pid: pid_t = 100,
        ppid: pid_t = 50,
        uid: uid_t = 501,
        name: String = "busy",
        state: ProcessState = .running,
        startTime: Date? = Date(timeIntervalSince1970: 500),
        cpu: Double?
    ) -> ProcessSample {
        ProcessSample(
            pid: pid,
            ppid: ppid,
            uid: uid,
            name: name,
            state: state,
            startTime: startTime,
            cpuPercent: cpu,
            memoryBytes: nil
        )
    }

    private func detector() -> RunawayDetector {
        RunawayDetector(cpuThresholdPercent: 90, sustainedSeconds: 300, currentUID: 501)
    }

    private func noPath(_: pid_t) -> String? { nil }

    @Test func flagsExactlyAtSustainedTimeNotBefore() {
        let d = detector()
        #expect(d.update(samples: [row(cpu: 95)], now: t0, executablePath: noPath).flagged.isEmpty)
        #expect(d.update(samples: [row(cpu: 90)], now: t0 + 299, executablePath: noPath).flagged.isEmpty)
        let u = d.update(samples: [row(cpu: 120)], now: t0 + 300, executablePath: noPath)
        #expect(u.flagged.count == 1)
        #expect(u.flagged.first?.overSince == t0)
        #expect(u.flagged.first?.cpuPercent == 120)
        #expect(u.flagged.first?.kind == .runaway)
    }

    @Test func dipResetsWindow() {
        let d = detector()
        _ = d.update(samples: [row(cpu: 95)], now: t0, executablePath: noPath)
        _ = d.update(samples: [row(cpu: 89.9)], now: t0 + 100, executablePath: noPath)
        _ = d.update(samples: [row(cpu: 95)], now: t0 + 200, executablePath: noPath)
        #expect(d.update(samples: [row(cpu: 95)], now: t0 + 300, executablePath: noPath).flagged.isEmpty)
        let u = d.update(samples: [row(cpu: 95)], now: t0 + 500, executablePath: noPath)
        #expect(u.flagged.first?.overSince == t0 + 200)
    }

    @Test func nilCPUResetsWindow() {
        let d = detector()
        _ = d.update(samples: [row(cpu: 95)], now: t0, executablePath: noPath)
        _ = d.update(samples: [row(cpu: nil)], now: t0 + 100, executablePath: noPath)
        _ = d.update(samples: [row(cpu: 95)], now: t0 + 200, executablePath: noPath)
        #expect(d.update(samples: [row(cpu: 95)], now: t0 + 300, executablePath: noPath).flagged.isEmpty)
    }

    @Test func pidReuseStartsNewTracking() {
        let d = detector()
        _ = d.update(samples: [row(cpu: 95)], now: t0, executablePath: noPath)
        let reused = row(startTime: Date(timeIntervalSince1970: 900), cpu: 95)
        _ = d.update(samples: [reused], now: t0 + 200, executablePath: noPath)
        #expect(d.update(samples: [reused], now: t0 + 300, executablePath: noPath).flagged.isEmpty)
        let u = d.update(samples: [reused], now: t0 + 500, executablePath: noPath)
        #expect(u.flagged.first?.overSince == t0 + 200)
    }

    @Test func processMissingFromSweepIsPruned() {
        let d = detector()
        _ = d.update(samples: [row(cpu: 95)], now: t0, executablePath: noPath)
        _ = d.update(samples: [], now: t0 + 100, executablePath: noPath)
        #expect(d.update(samples: [row(cpu: 95)], now: t0 + 300, executablePath: noPath).flagged.isEmpty)
    }

    @Test func newlyFlaggedOnceThenNotAgain() {
        let d = detector()
        _ = d.update(samples: [row(cpu: 95)], now: t0, executablePath: noPath)
        let first = d.update(samples: [row(cpu: 95)], now: t0 + 300, executablePath: noPath)
        #expect(first.newlyFlagged.map(\.pid) == [100])
        let second = d.update(samples: [row(cpu: 95)], now: t0 + 302, executablePath: noPath)
        #expect(second.flagged.map(\.pid) == [100])
        #expect(second.newlyFlagged.isEmpty)
    }

    @Test func requalifyAfterDipIsNewAgain() {
        let d = detector()
        _ = d.update(samples: [row(cpu: 95)], now: t0, executablePath: noPath)
        #expect(d.update(samples: [row(cpu: 95)], now: t0 + 300, executablePath: noPath).newlyFlagged.count == 1)
        _ = d.update(samples: [row(cpu: 10)], now: t0 + 310, executablePath: noPath)
        _ = d.update(samples: [row(cpu: 95)], now: t0 + 320, executablePath: noPath)
        let u = d.update(samples: [row(cpu: 95)], now: t0 + 620, executablePath: noPath)
        #expect(u.newlyFlagged.map(\.pid) == [100])
    }

    @Test func flaggedSortedByCPUDescending() {
        let d = detector()
        let rows = [
            row(pid: 1, name: "a", cpu: 100), row(pid: 2, name: "b", cpu: 300), row(pid: 3, name: "c", cpu: 200),
        ]
        _ = d.update(samples: rows, now: t0, executablePath: noPath)
        let u = d.update(samples: rows, now: t0 + 300, executablePath: noPath)
        #expect(u.flagged.map(\.pid) == [2, 3, 1])
        #expect(u.newlyFlagged.map(\.pid) == [2, 3, 1])
    }

    @Test func thresholdChangesApplyFromNextUpdate() {
        let d = detector()
        _ = d.update(samples: [row(cpu: 50)], now: t0, executablePath: noPath)
        d.cpuThresholdPercent = 40
        d.sustainedSeconds = 60
        _ = d.update(samples: [row(cpu: 50)], now: t0 + 10, executablePath: noPath)
        #expect(d.update(samples: [row(cpu: 50)], now: t0 + 70, executablePath: noPath).flagged.count == 1)
    }

    @Test func pathLookupOnlyForFlagged() {
        let d = detector()
        var looked: [pid_t] = []
        let lookup: (pid_t) -> String? = {
            looked.append($0)
            return nil
        }
        _ = d.update(samples: [row(pid: 1, cpu: 95), row(pid: 2, cpu: 5)], now: t0, executablePath: lookup)
        #expect(looked.isEmpty)
        _ = d.update(samples: [row(pid: 1, cpu: 95), row(pid: 2, cpu: 5)], now: t0 + 300, executablePath: lookup)
        #expect(looked == [1])
    }

    private func kind(ppid: pid_t = 1, uid: uid_t = 501, path: String?) -> RunawayKind? {
        let d = detector()
        let sample = row(ppid: ppid, uid: uid, cpu: 95)
        _ = d.update(samples: [sample], now: t0, executablePath: { _ in path })
        let u = d.update(samples: [sample], now: t0 + 300, executablePath: { _ in path })
        #expect(u.flagged.first?.executablePath == path)
        return u.flagged.first?.kind
    }

    @Test func orphanRule() {
        #expect(kind(path: "/Users/me/dev/bin/node") == .orphanedRunaway)
        #expect(kind(ppid: 77, path: "/Users/me/dev/bin/node") == .runaway)
        #expect(kind(uid: 0, path: "/Users/me/dev/bin/node") == .runaway)
        #expect(kind(path: "/System/Library/CoreServices/foo") == .runaway)
        #expect(kind(path: "/usr/libexec/bar") == .runaway)
        #expect(kind(path: "/usr/sbin/baz") == .runaway)
        #expect(kind(path: "/Library/Apple/System/qux") == .runaway)
        #expect(kind(path: "/Applications/Slack.app/Contents/Frameworks/Slack Helper.app/Contents/MacOS/x") == .runaway)
        #expect(kind(path: nil) == .runaway)
    }

    @Test func vmHostTable() {
        #expect(vmHost(name: "limactl", path: nil) == .colimaLima)
        #expect(vmHost(name: "qemu-system-aarch64", path: "/opt/homebrew/bin/qemu-system-aarch64") == .colimaLima)
        #expect(vmHost(name: "com.docker.virtualization", path: nil) == .dockerDesktop)
        #expect(vmHost(name: "com.docker.krun", path: nil) == .dockerDesktop)
        #expect(vmHost(name: "com.docker.hyperkit", path: nil) == .dockerDesktop)
        #expect(vmHost(name: "backend", path: "/Applications/Docker.app/Contents/MacOS/backend") == .dockerDesktop)
        #expect(vmHost(name: "OrbStack Helper", path: nil) == .orbStack)
        #expect(vmHost(name: "helper", path: "/Applications/OrbStack.app/Contents/MacOS/helper") == .orbStack)
        #expect(vmHost(name: "com.apple.Virtualization.VirtualMachine", path: nil) == .appleVirtualization)
        #expect(vmHost(name: "node", path: "/usr/local/bin/node") == nil)
        #expect(vmHost(name: "node", path: nil) == nil)
    }

    @Test func flaggedFindingCarriesVMHost() {
        let d = detector()
        let sample = row(name: "com.docker.krun", cpu: 300)
        _ = d.update(samples: [sample], now: t0, executablePath: noPath)
        #expect(
            d.update(samples: [sample], now: t0 + 300, executablePath: noPath).flagged.first?.vmHost == .dockerDesktop)
    }

    @Test func zombiesWithAndWithoutParent() {
        let samples = [
            row(pid: 10, ppid: 1, name: "parent", cpu: 1),
            row(pid: 30, ppid: 10, name: "z2", state: .zombie, cpu: nil),
            row(pid: 20, ppid: 10, name: "z1", state: .zombie, cpu: nil),
            row(pid: 40, ppid: 5, name: "z3", state: .zombie, cpu: nil),
            row(pid: 50, ppid: 10, name: "alive", cpu: 1),
        ]
        #expect(
            zombies(in: samples) == [
                ZombieInfo(pid: 40, ppid: 5, name: "z3", parentName: nil),
                ZombieInfo(pid: 20, ppid: 10, name: "z1", parentName: "parent"),
                ZombieInfo(pid: 30, ppid: 10, name: "z2", parentName: "parent"),
            ]
        )
    }

    @Test func noZombies() {
        #expect(zombies(in: [row(cpu: 1)]).isEmpty)
    }
}
