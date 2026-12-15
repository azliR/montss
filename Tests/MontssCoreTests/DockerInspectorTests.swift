import Foundation
import Testing

@testable import MontssCore

struct DockerInspectorTests {
    private let fixture = """
        {"BlockIO":"0B / 0B","CPUPerc":"152.30%","Container":"a1","ID":"a1b2c3","MemPerc":"12.50%","MemUsage":"1.2GiB / 7.6GiB","Name":"web","NetIO":"1kB / 2kB","PIDs":"12"}
        {"BlockIO":"0B / 0B","CPUPerc":"0.05%","Container":"d4","ID":"d4e5f6","MemPerc":"3.10%","MemUsage":"240MiB / 7.6GiB","Name":"db","NetIO":"1kB / 2kB","PIDs":"30"}

        {"BlockIO":"--","CPUPerc":"--","Container":"g7","ID":"g7h8i9","MemPerc":"--","MemUsage":"-- / --","Name":"starting","NetIO":"--","PIDs":"--"}
        """

    private func stat(_ name: String, cpu: Double?) -> ContainerStat {
        ContainerStat(id: name, name: name, cpuPercent: cpu, memPercent: nil, memUsage: "")
    }

    @Test func parsesThreeContainersIncludingDashRow() throws {
        let stats = try parseDockerStats(fixture)
        #expect(
            stats == [
                ContainerStat(
                    id: "a1b2c3",
                    name: "web",
                    cpuPercent: 152.30,
                    memPercent: 12.50,
                    memUsage: "1.2GiB / 7.6GiB"
                ),
                ContainerStat(
                    id: "d4e5f6", name: "db", cpuPercent: 0.05, memPercent: 3.10, memUsage: "240MiB / 7.6GiB"),
                ContainerStat(id: "g7h8i9", name: "starting", cpuPercent: nil, memPercent: nil, memUsage: "-- / --"),
            ]
        )
    }

    @Test func emptyOutputIsNoContainers() throws {
        #expect(try parseDockerStats("\n").isEmpty)
    }

    @Test func malformedLineThrows() {
        let bad = "Cannot connect to the Docker daemon"
        #expect(throws: DockerError.parse(line: bad)) {
            try parseDockerStats(fixture + "\n" + bad + "\n")
        }
    }

    @Test func missingKeyThrows() {
        let line = #"{"ID":"x","Name":"y","CPUPerc":"1%","MemPerc":"1%"}"#
        #expect(throws: DockerError.parse(line: line)) { try parseDockerStats(line) }
    }

    @Test func badPercentThrows() {
        let line = #"{"ID":"x","Name":"y","CPUPerc":"abc","MemPerc":"1%","MemUsage":"1 / 2"}"#
        #expect(throws: DockerError.parse(line: line)) { try parseDockerStats(line) }
    }

    @Test func culpritOrdering() {
        #expect(culprit([]) == nil)
        #expect(culprit([stat("a", cpu: 5), stat("b", cpu: 50), stat("c", cpu: nil)])?.name == "b")
        #expect(culprit([stat("z", cpu: 50), stat("m", cpu: 50)])?.name == "m")
        #expect(culprit([stat("z", cpu: nil), stat("a", cpu: 0)])?.name == "a")
        #expect(culprit([stat("z", cpu: nil), stat("m", cpu: nil)])?.name == "m")
    }

    @Test func locatePrefersPATH() {
        let found = locateDocker(environmentPATH: "/nope:/custom/bin", home: "/Users/me") {
            $0 == "/custom/bin/docker" || $0 == "/opt/homebrew/bin/docker"
        }
        #expect(found == "/custom/bin/docker")
    }

    @Test func locateFallsBackToFixedListInOrder() {
        var checked: [String] = []
        let found = locateDocker(environmentPATH: "/usr/bin:/bin", home: "/Users/me") {
            checked.append($0)
            return $0 == "/Users/me/.orbstack/bin/docker"
                || $0 == "/Applications/OrbStack.app/Contents/MacOS/xbin/docker"
        }
        #expect(found == "/Users/me/.orbstack/bin/docker")
        #expect(
            checked == [
                "/usr/bin/docker",
                "/bin/docker",
                "/opt/homebrew/bin/docker",
                "/usr/local/bin/docker",
                "/Applications/Docker.app/Contents/Resources/bin/docker",
                "/Users/me/.orbstack/bin/docker",
            ]
        )
    }

    @Test func locateNoneIsNil() {
        #expect(locateDocker(environmentPATH: nil, home: "/Users/me") { _ in false } == nil)
    }

    @Test func runCommandCapturesStdout() throws {
        let result = try runCommand(executable: "/bin/echo", arguments: ["hello"], environment: nil, timeout: 10)
        #expect(result == CommandResult(stdout: "hello\n", stderr: "", status: 0))
    }

    @Test func runCommandCapturesStderrAndStatus() throws {
        let result = try runCommand(
            executable: "/bin/sh",
            arguments: ["-c", "echo err >&2; exit 3"],
            environment: [:],
            timeout: 10
        )
        #expect(result == CommandResult(stdout: "", stderr: "err\n", status: 3))
    }

    @Test func runCommandTimesOut() {
        let started = Date()
        #expect(throws: DockerError.timeout(seconds: 0.5)) {
            try runCommand(executable: "/bin/sh", arguments: ["-c", "exec /bin/cat"], environment: nil, timeout: 0.5)
        }
        #expect(Date().timeIntervalSince(started) < 5)
    }

    @Test func runCommandLaunchFailureThrows() {
        #expect(throws: (any Error).self) {
            try runCommand(executable: "/nonexistent/docker", arguments: [], environment: nil, timeout: 1)
        }
    }

    @Test func errorMessages() {
        #expect(DockerError.notFound(searched: ["/a", "/b"]).message == "Docker CLI not found (searched /a, /b)")
        #expect(DockerError.failed(status: 1, stderr: "boom\n").message == "docker exited with status 1: boom")
        #expect(DockerError.timeout(seconds: 15).message == "docker did not respond within 15 s")
    }
}
