import Foundation
import MontssCore
import Observation

enum DockerState: Equatable {
    case idle
    case loading
    case loaded(culprit: ContainerStat?, all: [ContainerStat])
    case failed(String)
}

/// Owns one ProcessSampler + RunawayDetector on a private serial queue (only touched on `queue`).
final class RunawayScanner: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.montss.runaway-scan", qos: .utility)
    private let sampler = ProcessSampler()
    private let detector: RunawayDetector

    init(currentUID: uid_t) {
        detector = RunawayDetector(
            cpuThresholdPercent: 90,
            sustainedSeconds: 300,
            currentUID: currentUID
        )
    }

    func scan(
        cpuThreshold: Double,
        sustainedSeconds: TimeInterval,
        _ deliver: @escaping @MainActor @Sendable (RunawayUpdate, [ZombieInfo]) -> Void
    ) {
        queue.async {
            self.detector.cpuThresholdPercent = cpuThreshold
            self.detector.sustainedSeconds = sustainedSeconds
            let samples = self.sampler.sample()
            let update = self.detector.update(
                samples: samples,
                now: Date(),
                executablePath: { self.sampler.executablePath(pid: $0) }
            )
            let zombieList = zombies(in: samples)
            Task { @MainActor in deliver(update, zombieList) }
        }
    }
}

private enum DockerLoadOutcome {
    case loaded(path: String, stats: [ContainerStat])
    case failed(String)
}

private enum DockerStopOutcome {
    case stopped
    case failed(String)
}

private func loadDockerStats() -> DockerLoadOutcome {
    let home = NSHomeDirectory()
    guard
        let path = locateDocker(
            environmentPATH: ProcessInfo.processInfo.environment["PATH"],
            home: home,
            isExecutable: { FileManager.default.isExecutableFile(atPath: $0) }
        )
    else {
        return .failed(DockerError.notFound(searched: dockerCandidatePaths(home: home)).message)
    }
    do {
        let stats = try DockerInspector(dockerPath: path).stats()
        return .loaded(path: path, stats: stats)
    } catch let error as DockerError {
        return .failed(error.message)
    } catch {
        return .failed(error.localizedDescription)
    }
}

private func stopDockerContainer(dockerPath: String, containerID: String) -> DockerStopOutcome {
    do {
        try DockerInspector(dockerPath: dockerPath).stopContainer(id: containerID)
        return .stopped
    } catch let error as DockerError {
        return .failed(error.message)
    } catch {
        return .failed(error.localizedDescription)
    }
}

@MainActor
@Observable
final class RunawayMonitor {
    private(set) var flagged: [RunawayFinding] = []
    private(set) var zombieList: [ZombieInfo] = []
    private(set) var docker: DockerState = .idle
    private(set) var dockerMessage: String?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let notifier: Notifier
    @ObservationIgnored private let scanner: RunawayScanner
    @ObservationIgnored private let dockerQueue = DispatchQueue(label: "local.montss.docker", qos: .utility)
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private var dockerPath: String?

    init(settings: SettingsStore, notifier: Notifier) {
        self.settings = settings
        self.notifier = notifier
        self.scanner = RunawayScanner(currentUID: getuid())
    }

    func start() {
        guard timer == nil else { return }
        scanNow()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 30, repeating: .seconds(30), leeway: .seconds(5))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scanNow() }
        }
        timer.resume()
        self.timer = timer
    }

    func stopContainer(_ container: ContainerStat) {
        guard let dockerPath else {
            dockerMessage = "Could not stop \(container.name): Docker CLI not found"
            return
        }
        dockerQueue.async {
            let outcome = stopDockerContainer(dockerPath: dockerPath, containerID: container.id)
            Task { @MainActor in
                switch outcome {
                case .stopped:
                    self.dockerMessage = "Stopped container \(container.name)"
                    self.inspectDocker()
                case .failed(let message):
                    self.dockerMessage = "Could not stop \(container.name): \(message)"
                }
            }
        }
    }

    private func scanNow() {
        let current = settings.settings
        scanner.scan(
            cpuThreshold: current.runawayCPUPercent,
            sustainedSeconds: current.runawayMinutes * 60
        ) { [weak self] update, zombieList in
            self?.apply(update, zombieList: zombieList)
        }
    }

    private func apply(_ update: RunawayUpdate, zombieList: [ZombieInfo]) {
        flagged = update.flagged
        self.zombieList = zombieList
        let current = settings.settings
        for finding in update.newlyFlagged {
            notifier.postRunaway(
                finding,
                cpuThreshold: current.runawayCPUPercent,
                minutes: current.runawayMinutes
            )
        }
        if update.newlyFlagged.contains(where: { $0.vmHost != nil }) {
            inspectDocker()
        } else if !flagged.contains(where: { $0.vmHost != nil }) {
            docker = .idle
        }
    }

    private func inspectDocker() {
        docker = .loading
        dockerQueue.async {
            let outcome = loadDockerStats()
            Task { @MainActor in
                switch outcome {
                case .loaded(let path, let stats):
                    self.dockerPath = path
                    self.docker = .loaded(culprit: culprit(stats), all: stats)
                case .failed(let message):
                    self.docker = .failed(message)
                }
            }
        }
    }
}
