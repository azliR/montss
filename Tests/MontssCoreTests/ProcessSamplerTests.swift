import Darwin
import Foundation
import Testing

@testable import MontssCore

struct ProcessSamplerTests {
    @Test func ownProcessAndLaunchd() async throws {
        let sampler = ProcessSampler()
        let first = sampler.sample()
        // First sighting has no CPU baseline.
        #expect(first.first { $0.pid == getpid() }?.cpuPercent == nil)
        try await Task.sleep(for: .milliseconds(200))
        let rows = sampler.sample()

        let me = try #require(rows.first { $0.pid == getpid() })
        #expect(me.uid == getuid())
        #expect(me.ppid == getppid())
        #expect(!me.name.isEmpty)
        #expect(me.startTime != nil)
        #expect((me.memoryBytes ?? 0) > 0)
        #expect(me.cpuPercent != nil)

        let launchd = try #require(rows.first { $0.pid == 1 })
        #expect(launchd.uid == 0)
        #expect(launchd.name == "launchd")
        #expect(launchd.startTime != nil)
        // EPERM on rusage surfaces as nil, never 0.
        #expect(launchd.memoryBytes == nil)
        #expect(launchd.cpuPercent == nil)
    }

    @Test func busyChildShowsHighCPU() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        defer {
            child.terminate()
            child.waitUntilExit()
        }

        let sampler = ProcessSampler()
        _ = sampler.sample()
        try await Task.sleep(for: .milliseconds(500))
        let rows = sampler.sample()
        let busy = try #require(rows.first { $0.pid == child.processIdentifier })
        #expect(busy.name == "yes")
        #expect(busy.ppid == getpid())
        let cpu = try #require(busy.cpuPercent)
        #expect(cpu > 50)
    }

    @Test func executablePath() {
        let sampler = ProcessSampler()
        #expect(sampler.executablePath(pid: 1) == "/sbin/launchd")
        #expect(sampler.executablePath(pid: getpid())?.isEmpty == false)
    }
}
