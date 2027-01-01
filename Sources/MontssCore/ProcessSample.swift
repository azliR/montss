import Darwin
import Foundation

/// Scheduler state from the kernel's p_stat.
public enum ProcessState: Sendable, Equatable {
    case running, sleeping, idle, stopped, zombie, unknown
}

/// One process at one sweep of `ProcessSampler`.
public struct ProcessSample: Sendable, Equatable, Identifiable {
    public var id: pid_t { pid }
    public let pid: pid_t
    public let ppid: pid_t
    public let uid: uid_t
    public let name: String
    public let state: ProcessState
    /// nil if the kernel would not report it.
    public let startTime: Date?
    /// Per-core scale (4 busy cores = 400). nil: no permission, zombie, or first sighting.
    public let cpuPercent: Double?
    /// phys_footprint (Activity Monitor "Memory"); nil when not readable.
    public let memoryBytes: UInt64?

    public init(
        pid: pid_t,
        ppid: pid_t,
        uid: uid_t,
        name: String,
        state: ProcessState,
        startTime: Date?,
        cpuPercent: Double?,
        memoryBytes: UInt64?
    ) {
        self.pid = pid
        self.ppid = ppid
        self.uid = uid
        self.name = name
        self.state = state
        self.startTime = startTime
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
    }
}

public enum ProcessSort: Sendable {
    case cpu, memory, network
}

public enum KillOutcome: Sendable, Equatable {
    /// Exited after SIGTERM within the grace period.
    case terminated
    /// Needed SIGKILL.
    case killed
    /// Not running (or the PID now belongs to another process) before any signal was sent.
    case alreadyGone
    /// EPERM: owned by another user.
    case notPermitted
    case failed(errno: Int32)
}
