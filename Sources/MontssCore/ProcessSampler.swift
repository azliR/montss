import Darwin
import Foundation

/// Samples every process through libproc and sysctl (no shell-outs). Two to three syscalls per pid.
/// Not thread-safe: call `sample()` from one queue.
public final class ProcessSampler {
    private struct ProcessKey: Hashable {
        let pid: pid_t
        let startTime: Date?
    }

    private var previousCPUTimeNs: [ProcessKey: UInt64] = [:]
    private var previousWallNs: UInt64?
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64
    private let ownUID = getuid()

    public init() {
        // rusage CPU times are Mach absolute-time units (not ns on Apple Silicon).
        var timebase = mach_timebase_info_data_t()
        let kr = mach_timebase_info(&timebase)
        guard kr == KERN_SUCCESS, timebase.denom > 0 else {
            fatalError("mach_timebase_info failed: \(kr)")
        }
        timebaseNumer = UInt64(timebase.numer)
        timebaseDenom = UInt64(timebase.denom)
    }

    public func sample() -> [ProcessSample] {
        let pids = listAllPIDs()
        let wallNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let wallDeltaNs = previousWallNs.map { wallNs &- $0 }
        var marks: [ProcessKey: UInt64] = [:]
        marks.reserveCapacity(pids.count)
        var result: [ProcessSample] = []
        result.reserveCapacity(pids.count)

        for pid in pids {
            // Exited between listing and reading.
            guard let info = readKernelProcInfo(pid: pid) else { continue }
            let key = ProcessKey(pid: pid, startTime: info.startTime)
            let name = info.uid == ownUID ? (readLongName(pid: pid) ?? info.comm) : info.comm

            var cpuPercent: Double?
            var memoryBytes: UInt64?
            if let usage = readRusage(pid: pid) {
                let cpuNs = machToNs(usage.ri_user_time &+ usage.ri_system_time)
                marks[key] = cpuNs
                memoryBytes = usage.ri_phys_footprint
                if let wallDeltaNs, let previous = previousCPUTimeNs[key] {
                    cpuPercent = processCPUPercent(
                        previousCPUTimeNs: previous,
                        currentCPUTimeNs: cpuNs,
                        wallDeltaNs: wallDeltaNs
                    )
                }
            }

            result.append(
                ProcessSample(
                    pid: pid,
                    ppid: info.ppid,
                    uid: info.uid,
                    name: name,
                    state: processState(fromKernel: info.status),
                    startTime: info.startTime,
                    cpuPercent: cpuPercent,
                    memoryBytes: memoryBytes
                )
            )
        }

        // Replacing the map prunes marks of processes that disappeared or became unreadable.
        previousCPUTimeNs = marks
        previousWallNs = wallNs
        return result
    }

    /// Full executable path, or nil when the process is gone or not readable.
    public func executablePath(pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private func listAllPIDs() -> [pid_t] {
        var capacity = proc_listallpids(nil, 0)
        guard capacity > 0 else {
            fatalError("proc_listallpids(sizing) failed: errno \(errno)")
        }
        while true {
            capacity += 64
            var pids = [pid_t](repeating: 0, count: Int(capacity))
            let count = pids.withUnsafeMutableBytes {
                proc_listallpids($0.baseAddress, Int32($0.count))
            }
            guard count > 0 else {
                fatalError("proc_listallpids failed: errno \(errno)")
            }
            // A full buffer may have truncated the list: grow and retry.
            if count < capacity {
                return Array(pids.prefix(Int(count)))
            }
            capacity = count * 2
        }
    }

    private func readLongName(pid: pid_t) -> String? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let name = cString(info.pbi_name)
        return name.isEmpty ? nil : name
    }

    private func readRusage(pid: pid_t) -> rusage_info_v4? {
        var usage = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return rc == 0 ? usage : nil
    }

    private func machToNs(_ ticks: UInt64) -> UInt64 {
        // Split to avoid overflow of ticks * numer.
        (ticks / timebaseDenom) * timebaseNumer + (ticks % timebaseDenom) * timebaseNumer / timebaseDenom
    }
}

/// Fields of `kinfo_proc`, which the kernel returns for every user's processes (unlike PROC_PIDTBSDINFO).
struct KernelProcInfo {
    let ppid: pid_t
    let uid: uid_t
    let status: UInt32
    let comm: String
    let startTime: Date
}

/// sysctl {CTL_KERN, KERN_PROC, KERN_PROC_PID}; nil when the pid does not exist.
func readKernelProcInfo(pid: pid_t) -> KernelProcInfo? {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    var kp = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    guard sysctl(&mib, UInt32(mib.count), &kp, &size, nil, 0) == 0, size == MemoryLayout<kinfo_proc>.stride else {
        return nil
    }
    let start = kp.kp_proc.p_starttime
    return KernelProcInfo(
        ppid: kp.kp_eproc.e_ppid,
        uid: kp.kp_eproc.e_ucred.cr_uid,
        status: UInt32(kp.kp_proc.p_stat),
        comm: cString(kp.kp_proc.p_comm),
        startTime: Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    )
}

/// Decodes a fixed-size C char tuple up to the first NUL.
private func cString<T>(_ tuple: T) -> String {
    withUnsafeBytes(of: tuple) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}
