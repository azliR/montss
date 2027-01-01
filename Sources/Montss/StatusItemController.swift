import AppKit
import MontssCore
import SwiftUI

/// Owns the menu bar item: samples every 2 s, renders CPU, RAM and network speed colored by memory pressure,
/// and toggles the process list popover on click.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let sampler = SystemSampler()
    let settingsStore: SettingsStore
    let notifier: Notifier
    let monitor: RunawayMonitor
    let sleepMonitor: SleepMonitor
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private let processModel = ProcessListModel()
    private lazy var settingsWindow = SettingsWindowController(store: settingsStore, notifier: notifier)
    private var pressurePolicy = PressureAlertPolicy()
    private var popover: NSPopover?
    private var timer: DispatchSourceTimer?
    private var lastDrawn: DrawnState?

    init(settings: SettingsStore, notifier: Notifier, monitor: RunawayMonitor, sleepMonitor: SleepMonitor) {
        settingsStore = settings
        self.notifier = notifier
        self.monitor = monitor
        self.sleepMonitor = sleepMonitor
        super.init()
    }

    func start() {
        configureInteraction()
        tick()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 2, repeating: .seconds(2), leeway: .milliseconds(500))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.resume()
        self.timer = timer
    }

    /// Click behavior: the status item toggles a transient popover with the live process list.
    private func configureInteraction() {
        statusItem.button?.imagePosition = .imageTrailing
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover(_:))
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: ProcessListView(
                model: processModel,
                monitor: monitor,
                sleepMonitor: sleepMonitor,
                openSettings: { [weak self] in self?.showSettings() }
            )
        )
        popover.delegate = self
        self.popover = popover
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let popover, let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            processModel.start()
            sleepMonitor.popoverOpened()
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            processModel.stop()
            sleepMonitor.popoverClosed()
        }
    }

    private func showSettings() {
        popover?.performClose(nil)
        settingsWindow.show()
    }

    private func tick() {
        let snapshot = sampler.sample()
        let tier = alertTier(snapshot, thresholdPercent: settingsStore.settings.pressureThresholdPercent)
        if pressurePolicy.shouldNotify(tier: tier, now: Date()) {
            notifier.postPressure(pressurePercent: snapshot.pressurePercent)
        }
        let next = DrawnState(snapshot, tier: tier)
        // Each title change makes AppKit re-snapshot the status item (~20 ms), so skip small jitter.
        guard shouldRedraw(last: lastDrawn, next: next) else { return }
        lastDrawn = next
        render(text: menuBarText(snapshot), tier: tier)
        statusItem.button?.image = networkSpeedImage(snapshot.network)
    }

    private func render(text: String, tier: AlertTier) {
        guard let button = statusItem.button else { return }
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        switch tier {
        case .normal: break  // system default color adapts to light/dark/tinted menu bars
        case .warning: attributes[.foregroundColor] = NSColor.systemYellow
        case .critical: attributes[.foregroundColor] = NSColor.systemRed
        }
        button.attributedTitle = NSAttributedString(string: text, attributes: attributes)
    }
}
