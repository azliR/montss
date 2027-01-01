import Darwin
import Foundation

/// CPU usage of one process between two sweeps, per-core scale (not clamped to 100).
/// cpuTimeDeltaNs / wallDeltaNs * 100; nil if wallDeltaNs == 0 or current < previous.
public func processCPUPercent(previousCPUTimeNs: UInt64, currentCPUTimeNs: UInt64, wallDeltaNs: UInt64) -> Double? {
    guard wallDeltaNs > 0, currentCPUTimeNs >= previousCPUTimeNs else { return nil }
    return Double(currentCPUTimeNs - previousCPUTimeNs) / Double(wallDeltaNs) * 100
}

/// Filter by case-insensitive substring on name OR exact pid string, sort descending by key (nil sorts last,
/// ties by name then pid), then take `limit`. Sorting by network uses speed, then total bytes, and without a query
/// lists only processes in `network`.
public func rankProcesses(
    _ rows: [ProcessSample],
    sort: ProcessSort,
    query: String,
    limit: Int,
    network: [pid_t: ProcessNetworkUsage] = [:]
) -> [ProcessSample] {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    let filtered =
        trimmed.isEmpty
        ? (sort == .network ? rows.filter { network[$0.pid] != nil } : rows)
        : rows.filter { $0.name.localizedCaseInsensitiveContains(trimmed) || String($0.pid) == trimmed }
    func key(_ row: ProcessSample) -> (Double, Double)? {
        switch sort {
        case .cpu: row.cpuPercent.map { ($0, 0) }
        case .memory: row.memoryBytes.map { (Double($0), 0) }
        case .network:
            network[row.pid].map {
                ($0.speed.downloadBytesPerSecond + $0.speed.uploadBytesPerSecond, Double($0.totalBytes))
            }
        }
    }
    let sorted = filtered.sorted { a, b in
        switch (key(a), key(b)) {
        case (let ka?, let kb?) where ka != kb: return ka > kb
        case (.some, nil): return true
        case (nil, .some): return false
        default:
            if a.name != b.name { return a.name < b.name }
            return a.pid < b.pid
        }
    }
    return Array(sorted.prefix(max(limit, 0)))
}

/// True only if uid == currentUID, pid > 1, pid != ownPID, state != .zombie.
public func canForceQuit(_ row: ProcessSample, currentUID: uid_t, ownPID: pid_t) -> Bool {
    row.uid == currentUID && row.pid > 1 && row.pid != ownPID && row.state != .zombie
}

/// Kernel p_stat: 1 SIDL→idle, 2 SRUN→running, 3 SSLEEP→sleeping, 4 SSTOP→stopped, 5 SZOMB→zombie, else unknown.
func processState(fromKernel status: UInt32) -> ProcessState {
    switch status {
    case 1: .idle
    case 2: .running
    case 3: .sleeping
    case 4: .stopped
    case 5: .zombie
    default: .unknown
    }
}
