import Foundation
import MontssCore
import Observation

/// Owns one ProcessSampler and ProcessNetworkReader on a private serial queue; both are only touched on `queue`.
final class ProcessScanner: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.montss.process-scan", qos: .utility)
    private let sampler = ProcessSampler()
    private let networkReader: ProcessNetworkReader

    init() {
        networkReader = ProcessNetworkReader(queue: queue)
    }

    func scan(_ deliver: @escaping @MainActor @Sendable ([ProcessSample]) -> Void) {
        queue.async {
            let samples = self.sampler.sample()
            Task { @MainActor in deliver(samples) }
        }
    }

    func scanNetwork(_ deliver: @escaping @MainActor @Sendable (ProcessNetworkState) -> Void) {
        queue.async {
            self.networkReader.sample { state in
                Task { @MainActor in deliver(state) }
            }
        }
    }

    func stop() {
        queue.async { self.networkReader.stop() }
    }
}

private struct LaunchKey: Hashable {
    let pid: pid_t
    let startTime: Date?
}

struct ProcessDetail: Equatable {
    let sample: ProcessSample
    let launch: ProcessLaunchInfo
    let parentName: String?
    let childCount: Int
    let exited: Bool
}

@MainActor
@Observable
final class ProcessListModel {
    var sort: ProcessSort = .cpu { didSet { recompute() } }
    var query = "" { didSet { recompute() } }
    var confirmingPID: pid_t?
    private(set) var rows: [ProcessSample] = []
    /// "folder · args" under generic runtimes (bun, node, python…), keyed by pid.
    private(set) var hints: [pid_t: String] = [:]
    /// The process whose detail page is open; nil shows the list.
    private(set) var detail: ProcessDetail?
    private(set) var network: ProcessNetworkState = .measuring
    private(set) var totalCount = 0
    private(set) var statusMessage: String?
    let currentUID = getuid()
    let ownPID = getpid()
    @ObservationIgnored private var all: [ProcessSample] = []
    /// Launch info never changes for a process, so it is read once per (pid, start time).
    @ObservationIgnored private var launchCache: [LaunchKey: ProcessLaunchInfo] = [:]
    @ObservationIgnored private var scanner: ProcessScanner?
    @ObservationIgnored private var timer: DispatchSourceTimer?
    static let rowLimit = 50

    /// New scanner per open: CPU deltas must not span the time the popover was closed.
    func start() {
        guard timer == nil else { return }
        let scanner = ProcessScanner()
        self.scanner = scanner
        statusMessage = nil
        confirmingPID = nil
        scanNow()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        // First repeat after 0.5 s so CPU values appear quickly (first sweep has none).
        timer.schedule(deadline: .now() + 0.5, repeating: .seconds(2), leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scanNow() }
        }
        timer.resume()
        self.timer = timer
    }

    /// Stops scanning and drops all process data (idle cost is zero while closed).
    func stop() {
        timer?.cancel()
        timer = nil
        scanner?.stop()
        scanner = nil
        network = .measuring
        all = []
        rows = []
        totalCount = 0
        confirmingPID = nil
        hints = [:]
        launchCache = [:]
        detail = nil
    }

    func showDetail(_ row: ProcessSample) {
        confirmingPID = nil
        detail = makeDetail(for: row, exited: false)
    }

    func showParent() {
        guard let ppid = detail?.sample.ppid, let parent = all.first(where: { $0.pid == ppid }) else { return }
        showDetail(parent)
    }

    func closeDetail() {
        detail = nil
    }

    func canQuit(_ row: ProcessSample) -> Bool {
        canForceQuit(row, currentUID: currentUID, ownPID: ownPID)
    }

    func forceQuit(_ row: ProcessSample) {
        confirmingPID = nil
        if detail?.sample.pid == row.pid { detail = nil }
        Task {
            let outcome = await ForceQuitter.forceQuit(row)
            statusMessage = message(for: outcome, name: row.name)
            scanNow()
        }
    }

    private func scanNow() {
        guard let scanner else { return }
        scanner.scan { [weak self] samples in self?.apply(samples) }
        scanner.scanNetwork { [weak self, weak scanner] state in
            // A late answer from a closed popover must not show up in the next one.
            guard let self, let scanner, self.scanner === scanner else { return }
            network = state
            if sort == .network { recompute() }
        }
    }

    private func apply(_ samples: [ProcessSample]) {
        guard timer != nil else { return }
        all = samples
        totalCount = samples.count
        let live = Set(samples.map { LaunchKey(pid: $0.pid, startTime: $0.startTime) })
        launchCache = launchCache.filter { live.contains($0.key) }
        recompute()
        refreshDetail()
    }

    /// nil (unknown) until measured, and always for other users' processes, which macOS does not report.
    func networkSpeed(of row: ProcessSample) -> NetworkSpeed? {
        guard case .ready(let usage) = network, row.uid == currentUID else { return nil }
        return usage[row.pid]?.speed ?? NetworkSpeed(downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)
    }

    private func recompute() {
        var usage: [pid_t: ProcessNetworkUsage] = [:]
        if case .ready(let current) = network { usage = current }
        rows = rankProcesses(all, sort: sort, query: query, limit: Self.rowLimit, network: usage)
        var hints: [pid_t: String] = [:]
        for row in rows where row.uid == currentUID && isGenericRuntime(row.name) {
            let info = launchInfo(for: row)
            if let args = info.arguments,
                let hint = commandHint(arguments: args, workingDirectory: info.workingDirectory)
            {
                hints[row.pid] = hint
            }
        }
        if hints != self.hints { self.hints = hints }
    }

    private func launchInfo(for row: ProcessSample) -> ProcessLaunchInfo {
        let key = LaunchKey(pid: row.pid, startTime: row.startTime)
        if let cached = launchCache[key] { return cached }
        let info = readLaunchInfo(pid: row.pid)
        launchCache[key] = info
        return info
    }

    /// Keeps the open detail page live; a process that exited (or whose pid was reused) stays shown as exited.
    private func refreshDetail() {
        guard let detail, !detail.exited else { return }
        let current = all.first { $0.pid == detail.sample.pid && $0.startTime == detail.sample.startTime }
        self.detail = makeDetail(for: current ?? detail.sample, exited: current == nil)
    }

    private func makeDetail(for row: ProcessSample, exited: Bool) -> ProcessDetail {
        let parent = all.first { $0.pid == row.ppid }
        return ProcessDetail(
            sample: row,
            launch: launchInfo(for: row),
            parentName: parent?.name,
            childCount: all.lazy.filter { $0.ppid == row.pid }.count,
            exited: exited
        )
    }

    private func message(for outcome: KillOutcome, name: String) -> String {
        switch outcome {
        case .terminated:
            "Quit \(name)"
        case .killed:
            "Killed \(name) (it ignored the quit request)"
        case .alreadyGone:
            "\(name) had already exited"
        case .notPermitted:
            "Not allowed to quit \(name)"
        case .failed(let e):
            "Could not quit \(name): \(String(cString: strerror(e)))"
        }
    }
}
