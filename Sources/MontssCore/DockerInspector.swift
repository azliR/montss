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
/// Throws `DockerError.timeout` if it had to be terminated (SIGTERM, then SIGKILL after 2 s); launch failures
/// throw `POSIXError`.
///
/// Everything happens on the calling thread (posix_spawn, poll, waitpid). Waiting on work queued elsewhere
/// (GCD, Foundation's process monitor) deadlocked when several callers blocked the few threads available.
public func runCommand(
    executable: String,
    arguments: [String],
    environment: [String: String]?,
    timeout: TimeInterval
) throws -> CommandResult {
    let stdoutPipe = try makePipe()
    let stderrPipe = try makePipe()
    let stdinFD = open("/dev/null", O_RDONLY | O_CLOEXEC)
    guard stdinFD >= 0 else { throw posixError() }
    defer { close(stdinFD) }

    let pid: pid_t
    do {
        defer {
            close(stdoutPipe.write)
            close(stderrPipe.write)
        }
        pid = try spawn(
            executable: executable,
            arguments: arguments,
            environment: environment,
            stdin: stdinFD,
            stdout: stdoutPipe.write,
            stderr: stderrPipe.write
        )
    } catch {
        close(stdoutPipe.read)
        close(stderrPipe.read)
        throw error
    }

    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(timeout))
    var killDeadline: ContinuousClock.Instant?
    // A grandchild may keep the pipes open after the child is killed: stop reading 2 s after SIGKILL.
    var abandonAt: ContinuousClock.Instant?
    var timedOut = false
    var outputs = [Data(), Data()]
    var openFDs: [Int32?] = [stdoutPipe.read, stderrPipe.read]
    defer { for fd in openFDs.compactMap({ $0 }) { close(fd) } }
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)

    while openFDs.contains(where: { $0 != nil }) {
        let now = clock.now
        if !timedOut && now >= deadline {
            timedOut = true
            kill(pid, SIGTERM)
            killDeadline = now.advanced(by: .seconds(2))
        } else if let due = killDeadline, now >= due {
            kill(pid, SIGKILL)
            killDeadline = nil
            abandonAt = now.advanced(by: .seconds(2))
        } else if let abandonAt, now >= abandonAt {
            break
        }
        let nextDue = killDeadline ?? abandonAt ?? deadline
        let waitMs = Int32(clamping: max(1, (nextDue - now).components.seconds * 1000 + 1))

        var pollFDs = openFDs.compactMap { $0 }.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        let ready = poll(&pollFDs, nfds_t(pollFDs.count), min(waitMs, 1000))
        if ready < 0 {
            if errno == EINTR { continue }
            throw posixError()
        }
        for p in pollFDs where p.revents != 0 {
            guard let index = openFDs.firstIndex(of: p.fd) else { continue }
            let count = read(p.fd, &buffer, buffer.count)
            if count > 0 {
                outputs[index].append(contentsOf: buffer[..<count])
            } else if count == 0 {
                close(p.fd)
                openFDs[index] = nil
            } else if errno != EINTR && errno != EAGAIN {
                throw posixError()
            }
        }
    }

    // Pipes closed: the child exited or closed them itself. Bounded by the same timeout and kill rules.
    var status: Int32 = 0
    while true {
        let result = waitpid(pid, &status, timedOut ? 0 : WNOHANG)
        if result == pid { break }
        if result < 0 {
            if errno == EINTR { continue }
            throw posixError()
        }
        if clock.now >= deadline {
            timedOut = true
            kill(pid, SIGKILL)
        } else {
            usleep(10_000)
        }
    }

    if timedOut { throw DockerError.timeout(seconds: timeout) }
    return CommandResult(
        stdout: String(decoding: outputs[0], as: UTF8.self),
        stderr: String(decoding: outputs[1], as: UTF8.self),
        status: exitCode(status)
    )
}

/// Exit status for a normal exit, the signal number when killed by a signal.
private func exitCode(_ status: Int32) -> Int32 {
    let signal = status & 0x7f
    return signal == 0 ? (status >> 8) & 0xff : signal
}

private func makePipe() throws -> (read: Int32, write: Int32) {
    var fds: [Int32] = [0, 0]
    guard pipe(&fds) == 0 else { throw posixError() }
    for fd in fds { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
    return (fds[0], fds[1])
}

private func spawn(
    executable: String,
    arguments: [String],
    environment: [String: String]?,
    stdin: Int32,
    stdout: Int32,
    stderr: Int32
) throws -> pid_t {
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    posix_spawn_file_actions_adddup2(&actions, stdin, STDIN_FILENO)
    posix_spawn_file_actions_adddup2(&actions, stdout, STDOUT_FILENO)
    posix_spawn_file_actions_adddup2(&actions, stderr, STDERR_FILENO)

    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    // Only fds 0-2 reach the child, so a concurrent spawn cannot inherit another call's pipes. Signal mask and
    // dispositions start clean: an inherited blocked or ignored SIGTERM would make every timeout need SIGKILL.
    var noSignals = sigset_t()
    sigemptyset(&noSignals)
    var allSignals = sigset_t()
    sigfillset(&allSignals)
    posix_spawnattr_setsigmask(&attributes, &noSignals)
    posix_spawnattr_setsigdefault(&attributes, &allSignals)
    posix_spawnattr_setflags(
        &attributes,
        Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF)
    )

    let argv = ([executable] + arguments).map { strdup($0) } + [nil]
    defer { for arg in argv { free(arg) } }
    let envStrings = environment.map { env in env.map { strdup("\($0.key)=\($0.value)") } + [nil] }
    defer { for entry in envStrings ?? [] { free(entry) } }

    var pid: pid_t = 0
    let rc =
        envStrings.map { posix_spawn(&pid, executable, &actions, &attributes, argv, $0) }
        ?? posix_spawn(&pid, executable, &actions, &attributes, argv, environ)
    guard rc == 0 else { throw POSIXError(POSIXErrorCode(rawValue: rc) ?? .EIO) }
    return pid
}

private func posixError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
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
