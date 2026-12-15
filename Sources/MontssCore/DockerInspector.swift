import Foundation

/// One row of `docker stats --no-stream`.
public struct ContainerStat: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    /// nil when docker reports "--" (container starting/stopping).
    public let cpuPercent: Double?
    public let memPercent: Double?
    /// As docker prints it, e.g. "1.2GiB / 7.6GiB".
    public let memUsage: String

    public init(id: String, name: String, cpuPercent: Double?, memPercent: Double?, memUsage: String) {
        self.id = id
        self.name = name
        self.cpuPercent = cpuPercent
        self.memPercent = memPercent
        self.memUsage = memUsage
    }
}

public struct CommandResult: Sendable, Equatable {
    public let stdout: String
    public let stderr: String
    public let status: Int32

    public init(stdout: String, stderr: String, status: Int32) {
        self.stdout = stdout
        self.stderr = stderr
        self.status = status
    }
}

public enum DockerError: Error, Equatable {
    case notFound(searched: [String])
    case failed(status: Int32, stderr: String)
    case timeout(seconds: Double)
    case parse(line: String)

    /// Short English text for the UI.
    public var message: String {
        switch self {
        case .notFound(let searched):
            "Docker CLI not found (searched \(searched.joined(separator: ", ")))"
        case .failed(let status, let stderr):
            "docker exited with status \(status): \(stderr.trimmingCharacters(in: .whitespacesAndNewlines))"
        case .timeout(let seconds):
            "docker did not respond within \(Int(seconds.rounded())) s"
        case .parse(let line):
            "Unexpected docker stats output: \(line)"
        }
    }
}

/// Parses `docker stats --no-stream --format '{{json .}}'`: one JSON object per non-empty line.
/// Any malformed line throws; none are skipped.
public func parseDockerStats(_ output: String) throws -> [ContainerStat] {
    var result: [ContainerStat] = []
    for rawLine in output.split(whereSeparator: \.isNewline) {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        if line.isEmpty { continue }
        guard
            let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
            let id = object["ID"] as? String,
            let name = object["Name"] as? String,
            let cpuText = object["CPUPerc"] as? String,
            let memText = object["MemPerc"] as? String,
            let memUsage = object["MemUsage"] as? String,
            let cpu = parseDockerPercent(cpuText),
            let mem = parseDockerPercent(memText)
        else { throw DockerError.parse(line: line) }
        result.append(ContainerStat(id: id, name: name, cpuPercent: cpu, memPercent: mem, memUsage: memUsage))
    }
    return result
}

/// "12.34%" → 12.34, "--" → .some(nil) (docker has no value yet); anything else → nil (malformed).
private func parseDockerPercent(_ text: String) -> Double?? {
    if text == "--" { return .some(nil) }
    guard text.hasSuffix("%"), let value = Double(text.dropLast()) else { return nil }
    return value
}

/// Container using the most CPU; nil cpu sorts last, ties by name.
public func culprit(_ stats: [ContainerStat]) -> ContainerStat? {
    stats.min { a, b in
        switch (a.cpuPercent, b.cpuPercent) {
        case (let ca?, let cb?) where ca != cb: return ca > cb
        case (.some, nil): return true
        case (nil, .some): return false
        default: return a.name < b.name
        }
    }
}

/// Fixed install locations, checked after PATH (GUI apps get a minimal PATH).
public func dockerCandidatePaths(home: String) -> [String] {
    [
        "/opt/homebrew/bin/docker",
        "/usr/local/bin/docker",
        "/Applications/Docker.app/Contents/Resources/bin/docker",
        "\(home)/.orbstack/bin/docker",
        "/Applications/OrbStack.app/Contents/MacOS/xbin/docker",
    ]
}

/// First executable docker binary: each PATH entry, then `dockerCandidatePaths`. nil if none.
public func locateDocker(environmentPATH: String?, home: String, isExecutable: (String) -> Bool) -> String? {
    let fromPATH = (environmentPATH ?? "").split(separator: ":").filter { !$0.isEmpty }.map { "\($0)/docker" }
    return (fromPATH + dockerCandidatePaths(home: home)).first(where: isExecutable)
}

/// Runs a process to completion and captures its output. Blocking: call from a background queue.
/// Throws `DockerError.timeout` if it had to be terminated; launch failures propagate.
public func runCommand(
    executable: String,
    arguments: [String],
    environment: [String: String]?,
    timeout: TimeInterval
) throws -> CommandResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    if let environment { process.environment = environment }
    let stdinPipe = Pipe()
    let stdoutPipe = Pipe()
    let stderrPipe = Pipe()
    process.standardInput = stdinPipe
    process.standardOutput = stdoutPipe
    process.standardError = stderrPipe

    try process.run()

    let timedOut = TimeoutFlag()
    let killer = DispatchWorkItem {
        timedOut.set()
        process.terminate()
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: killer)

    // Drain both pipes concurrently so a full stderr buffer cannot block the child.
    let stderrBox = DataBox()
    let group = DispatchGroup()
    DispatchQueue.global(qos: .utility).async(group: group) {
        stderrBox.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
    }
    let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
    group.wait()
    process.waitUntilExit()
    killer.cancel()
    try stdinPipe.fileHandleForWriting.close()

    if timedOut.isSet { throw DockerError.timeout(seconds: timeout) }
    return CommandResult(
        stdout: String(decoding: stdoutData, as: UTF8.self),
        stderr: String(decoding: stderrBox.data, as: UTF8.self),
        status: process.terminationStatus
    )
}

private final class TimeoutFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

/// Written by one queue, read after `DispatchGroup.wait()`.
private final class DataBox: @unchecked Sendable {
    var data = Data()
}

/// Thin wrapper over the docker CLI (the only shell-out in Montss; it is not used for sampling).
public struct DockerInspector: Sendable {
    public let dockerPath: String

    public init(dockerPath: String) {
        self.dockerPath = dockerPath
    }

    public func stats() throws -> [ContainerStat] {
        let result = try run(["stats", "--no-stream", "--format", "{{json .}}"], timeout: 15)
        return try parseDockerStats(result.stdout)
    }

    public func stopContainer(id: String) throws {
        _ = try run(["stop", id], timeout: 30)
    }

    private func run(_ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
        let result = try runCommand(
            executable: dockerPath,
            arguments: arguments,
            environment: environment(),
            timeout: timeout
        )
        guard result.status == 0 else { throw DockerError.failed(status: result.status, stderr: result.stderr) }
        return result
    }

    /// Inherited environment with the docker binary's directory and common bin dirs first on PATH
    /// (credential helpers and colima's docker context need them).
    private func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let dockerDir = URL(fileURLWithPath: dockerPath).deletingLastPathComponent().path
        var parts = [dockerDir, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        if let existing = env["PATH"], !existing.isEmpty { parts.append(existing) }
        env["PATH"] = parts.joined(separator: ":")
        return env
    }
}
