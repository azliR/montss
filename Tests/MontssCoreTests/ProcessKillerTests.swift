import Darwin
import Foundation
import Testing

@testable import MontssCore

@Suite(.serialized)
struct ProcessKillerTests {
    private func spawn(_ path: String, _ args: [String]) throws -> Process {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: path)
        child.arguments = args
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        return child
    }

    private func startTime(_ pid: pid_t) throws -> Date {
        try #require(readKernelProcInfo(pid: pid)).startTime
    }

    @Test func sigtermTerminates() async throws {
        let child = try spawn("/bin/sleep", ["60"])
        let outcome = await ProcessKiller.forceQuit(
            pid: child.processIdentifier,
            startTime: try startTime(child.processIdentifier)
        )
        child.waitUntilExit()
        #expect(outcome == .terminated)
        #expect(child.terminationReason == .uncaughtSignal)
        #expect(child.terminationStatus == SIGTERM)
    }

    @Test func sigtermIgnoredNeedsKill() async throws {
        let child = try spawn("/bin/sh", ["-c", "trap \"\" TERM; exec /bin/sleep 60"])
        let pid = child.processIdentifier
        // Wait until sh has installed the trap and exec'd sleep, so SIGTERM is really ignored.
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while readKernelProcInfo(pid: pid)?.comm != "sleep" {
            #expect(clock.now < deadline, "child never exec'd sleep")
            if clock.now >= deadline { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let outcome = await ProcessKiller.forceQuit(pid: pid, startTime: try startTime(pid), grace: .milliseconds(500))
        child.waitUntilExit()
        #expect(outcome == .killed)
        #expect(child.terminationStatus == SIGKILL)
    }

    @Test func wrongStartTimeIsAlreadyGone() async throws {
        let child = try spawn("/bin/sleep", ["60"])
        defer {
            child.terminate()
            child.waitUntilExit()
        }
        let outcome = await ProcessKiller.forceQuit(
            pid: child.processIdentifier,
            startTime: Date(timeIntervalSince1970: 1)
        )
        #expect(outcome == .alreadyGone)
        #expect(child.isRunning)
    }

    @Test func nilStartTimeRefused() async {
        #expect(await ProcessKiller.forceQuit(pid: getpid(), startTime: nil) == .failed(errno: EINVAL))
    }

    @Test func launchdNotPermitted() async throws {
        let launchd = try #require(ProcessSampler().sample().first { $0.pid == 1 })
        let outcome = await ProcessKiller.forceQuit(pid: 1, startTime: launchd.startTime)
        #expect(outcome == .notPermitted)
    }
}
