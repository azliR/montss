import Darwin
import Foundation

public enum RunawayKind: Sendable, Equatable {
    case runaway, orphanedRunaway
}

/// Process that hosts a container/VM; the real culprit lives inside it.
public enum VMHost: Sendable, Equatable {
    case colimaLima, dockerDesktop, orbStack
    /// Used by Lima vz, Docker Desktop and OrbStack; owner unknown.
    case appleVirtualization
}

public struct RunawayFinding: Sendable, Equatable, Identifiable {
    public var id: pid_t { pid }
    public let pid: pid_t
    public let ppid: pid_t
    public let name: String
    public let startTime: Date?
    public let kind: RunawayKind
    /// Latest sample.
    public let cpuPercent: Double
    public let overSince: Date
    public let executablePath: String?
    public let vmHost: VMHost?

    public init(
        pid: pid_t,
        ppid: pid_t,
        name: String,
        startTime: Date?,
        kind: RunawayKind,
        cpuPercent: Double,
        overSince: Date,
        executablePath: String?,
        vmHost: VMHost?
    ) {
        self.pid = pid
        self.ppid = ppid
        self.name = name
        self.startTime = startTime
        self.kind = kind
        self.cpuPercent = cpuPercent
        self.overSince = overSince
        self.executablePath = executablePath
        self.vmHost = vmHost
    }
}

public struct RunawayUpdate: Sendable, Equatable {
    /// Sorted by cpu descending (ties by name, then pid).
    public let flagged: [RunawayFinding]
    /// Subset of `flagged` not reported by an earlier update (same order).
    public let newlyFlagged: [RunawayFinding]
}

/// Flags processes whose CPU stayed at/above a threshold in every sample for a sustained window.
/// Not thread-safe: call `update` from one queue.
public final class RunawayDetector {
    private struct Key: Hashable {
        let pid: pid_t
        let startTime: Date?
    }

    public static let defaultSystemPathPrefixes = ["/System/", "/usr/libexec/", "/usr/sbin/", "/Library/Apple/"]

    /// Per-core scale. Changes apply from the next update.
    public var cpuThresholdPercent: Double
    /// Changes apply from the next update.
    public var sustainedSeconds: TimeInterval
    private let currentUID: uid_t
    private let systemPathPrefixes: [String]
    private var firstOverAt: [Key: Date] = [:]
    private var reported: Set<Key> = []

    public init(
        cpuThresholdPercent: Double,
        sustainedSeconds: TimeInterval,
        currentUID: uid_t,
        systemPathPrefixes: [String] = RunawayDetector.defaultSystemPathPrefixes
    ) {
        self.cpuThresholdPercent = cpuThresholdPercent
        self.sustainedSeconds = sustainedSeconds
        self.currentUID = currentUID
        self.systemPathPrefixes = systemPathPrefixes
    }

    /// `executablePath` is only called for flagged processes.
    public func update(samples: [ProcessSample], now: Date, executablePath: (pid_t) -> String?) -> RunawayUpdate {
        var seen: Set<Key> = []
        var flagged: [RunawayFinding] = []
        var newlyFlagged: [Key] = []

        for sample in samples {
            let key = Key(pid: sample.pid, startTime: sample.startTime)
            seen.insert(key)
            // Sustained means every sample over: a dip or an unknown reading restarts the window.
            guard let cpu = sample.cpuPercent, cpu >= cpuThresholdPercent else {
                firstOverAt[key] = nil
                reported.remove(key)
                continue
            }
            let since = firstOverAt[key] ?? now
            firstOverAt[key] = since
            guard now.timeIntervalSince(since) >= sustainedSeconds else { continue }

            let path = executablePath(sample.pid)
            flagged.append(
                RunawayFinding(
                    pid: sample.pid,
                    ppid: sample.ppid,
                    name: sample.name,
                    startTime: sample.startTime,
                    kind: isOrphan(sample, path: path) ? .orphanedRunaway : .runaway,
                    cpuPercent: cpu,
                    overSince: since,
                    executablePath: path,
                    vmHost: vmHost(name: sample.name, path: path)
                )
            )
            if reported.insert(key).inserted { newlyFlagged.append(key) }
        }

        firstOverAt = firstOverAt.filter { seen.contains($0.key) }
        reported = reported.intersection(seen)

        flagged.sort { a, b in
            if a.cpuPercent != b.cpuPercent { return a.cpuPercent > b.cpuPercent }
            if a.name != b.name { return a.name < b.name }
            return a.pid < b.pid
        }
        let newKeys = Set(newlyFlagged)
        let fresh = flagged.filter { newKeys.contains(Key(pid: $0.pid, startTime: $0.startTime)) }
        return RunawayUpdate(flagged: flagged, newlyFlagged: fresh)
    }

    /// Reparented to launchd, ours, known non-system path, not inside an .app bundle
    /// (GUI apps and their helpers also have ppid 1).
    private func isOrphan(_ sample: ProcessSample, path: String?) -> Bool {
        guard sample.ppid == 1, sample.uid == currentUID, let path else { return false }
        if systemPathPrefixes.contains(where: { path.hasPrefix($0) }) { return false }
        return !path.contains(".app/")
    }
}

/// Which container/VM product a process belongs to, or nil if it is not a VM host.
public func vmHost(name: String, path: String?) -> VMHost? {
    if name == "limactl" || name.hasPrefix("qemu-system-") { return .colimaLima }
    if name.hasPrefix("com.docker.") || path?.contains("/Docker.app/") == true { return .dockerDesktop }
    if name.hasPrefix("OrbStack") || path?.contains("/OrbStack.app/") == true { return .orbStack }
    if name == "com.apple.Virtualization.VirtualMachine" { return .appleVirtualization }
    return nil
}

public struct ZombieInfo: Sendable, Equatable, Identifiable {
    public var id: pid_t { pid }
    public let pid: pid_t
    public let ppid: pid_t
    public let name: String
    /// nil when the parent is not in the same sweep.
    public let parentName: String?

    public init(pid: pid_t, ppid: pid_t, name: String, parentName: String?) {
        self.pid = pid
        self.ppid = ppid
        self.name = name
        self.parentName = parentName
    }
}

/// Zombies in one sweep, sorted by ppid then pid.
public func zombies(in samples: [ProcessSample]) -> [ZombieInfo] {
    let names = Dictionary(samples.map { ($0.pid, $0.name) }, uniquingKeysWith: { first, _ in first })
    return
        samples
        .filter { $0.state == .zombie }
        .map { ZombieInfo(pid: $0.pid, ppid: $0.ppid, name: $0.name, parentName: names[$0.ppid]) }
        .sorted { ($0.ppid, $0.pid) < ($1.ppid, $1.pid) }
}
