import AppKit
import MontssCore

@MainActor
enum ForceQuitter {
    /// GUI apps: NSRunningApplication.forceTerminate, wait up to 3 s for isTerminated; otherwise (or if that fails) signals via ProcessKiller.
    static func forceQuit(_ row: ProcessSample) async -> KillOutcome {
        if let app = NSRunningApplication(processIdentifier: row.pid), app.forceTerminate() {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(3))
            while !app.isTerminated {
                if clock.now >= deadline { break }
                do {
                    try await Task.sleep(for: .milliseconds(100))
                } catch is CancellationError {
                    return .failed(errno: ECANCELED)
                } catch {
                    fatalError("Task.sleep threw unexpected error: \(error)")
                }
            }
            if app.isTerminated {
                return .terminated
            }
        }
        return await ProcessKiller.forceQuit(pid: row.pid, startTime: row.startTime)
    }
}
