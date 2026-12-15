import Foundation
import MontssCore
import Observation

/// Owns one ProcessSampler on a private serial queue. `sampler` is only touched on `queue`.
final class ProcessScanner: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.montss.process-scan", qos: .utility)
    private let sampler = ProcessSampler()

    func scan(_ deliver: @escaping @MainActor @Sendable ([ProcessSample]) -> Void) {
        queue.async {
            let samples = self.sampler.sample()
            Task { @MainActor in deliver(samples) }
        }
    }
}

@MainActor
@Observable
final class ProcessListModel {
    var sort: ProcessSort = .cpu { didSet { recompute() } }
    var query = "" { didSet { recompute() } }
    var confirmingPID: pid_t?
    private(set) var rows: [ProcessSample] = []
    private(set) var totalCount = 0
    private(set) var statusMessage: String?
    let currentUID = getuid()
    let ownPID = getpid()
    @ObservationIgnored private var all: [ProcessSample] = []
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
        scanner = nil
        all = []
        rows = []
        totalCount = 0
        confirmingPID = nil
    }

    func canQuit(_ row: ProcessSample) -> Bool {
        canForceQuit(row, currentUID: currentUID, ownPID: ownPID)
    }

    func forceQuit(_ row: ProcessSample) {
        confirmingPID = nil
        Task {
            let outcome = await ForceQuitter.forceQuit(row)
            statusMessage = message(for: outcome, name: row.name)
            scanNow()
        }
    }

    private func scanNow() {
        scanner?.scan { [weak self] samples in self?.apply(samples) }
    }

    private func apply(_ samples: [ProcessSample]) {
        guard timer != nil else { return }
        all = samples
        totalCount = samples.count
        recompute()
    }

    private func recompute() {
        rows = rankProcesses(all, sort: sort, query: query, limit: Self.rowLimit)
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
