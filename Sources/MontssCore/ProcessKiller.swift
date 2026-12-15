import Darwin
import Foundation

/// Force-quits a process with signals: SIGTERM, wait `grace`, then SIGKILL.
/// GUI apps should go through NSRunningApplication in the app target instead.
public enum ProcessKiller {
    private enum WaitResult {
        case exited, timedOut, cancelled
    }

    /// `startTime` must be the target's start time from `ProcessSampler`; it guards against PID reuse.
    /// Task cancellation while waiting returns `.failed(errno: ECANCELED)`.
    public static func forceQuit(pid: pid_t, startTime: Date?, grace: Duration = .seconds(3)) async -> KillOutcome {
        guard let startTime else { return .failed(errno: EINVAL) }
        guard !isGone(pid: pid, startTime: startTime) else { return .alreadyGone }

        if kill(pid, SIGTERM) != 0 {
            let err = errno
            switch err {
            case EPERM: return .notPermitted
            case ESRCH: return .alreadyGone
            default: return .failed(errno: err)
            }
        }
        switch await waitForExit(pid: pid, startTime: startTime, timeout: grace) {
        case .exited: return .terminated
        case .cancelled: return .failed(errno: ECANCELED)
        case .timedOut: break
        }

        if kill(pid, SIGKILL) != 0 {
            let err = errno
            switch err {
            // Exited between the last poll and SIGKILL.
            case ESRCH: return .terminated
            case EPERM: return .notPermitted
            default: return .failed(errno: err)
            }
        }
        switch await waitForExit(pid: pid, startTime: startTime, timeout: .seconds(1)) {
        case .exited: return .killed
        case .cancelled: return .failed(errno: ECANCELED)
        case .timedOut: return .failed(errno: ETIMEDOUT)
        }
    }

    /// Gone: no such pid, pid reused by another process, or a zombie (already exited, waiting to be reaped).
    private static func isGone(pid: pid_t, startTime: Date) -> Bool {
        guard let info = readKernelProcInfo(pid: pid) else { return true }
        return info.startTime != startTime || processState(fromKernel: info.status) == .zombie
    }

    private static func waitForExit(pid: pid_t, startTime: Date, timeout: Duration) async -> WaitResult {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            if isGone(pid: pid, startTime: startTime) { return .exited }
            if clock.now >= deadline { return .timedOut }
            do {
                try await Task.sleep(for: .milliseconds(100))
            } catch is CancellationError {
                return .cancelled
            } catch {
                fatalError("Task.sleep threw unexpected error: \(error)")
            }
        }
    }
}
