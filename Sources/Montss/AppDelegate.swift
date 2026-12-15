import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settingsStore: SettingsStore?
    private var notifier: Notifier?
    private var monitor: RunawayMonitor?
    private var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settingsStore = SettingsStore()
        let notifier = Notifier()
        let monitor = RunawayMonitor(settings: settingsStore, notifier: notifier)
        let controller = StatusItemController(settings: settingsStore, notifier: notifier, monitor: monitor)
        notifier.start()
        monitor.start()
        controller.start()
        self.settingsStore = settingsStore
        self.notifier = notifier
        self.monitor = monitor
        self.statusController = controller
    }
}
