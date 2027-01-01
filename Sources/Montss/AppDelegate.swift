import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settingsStore: SettingsStore?
    private var notifier: Notifier?
    private var monitor: RunawayMonitor?
    private var sleepMonitor: SleepMonitor?
    private var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        let settingsStore = SettingsStore()
        let notifier = Notifier()
        let monitor = RunawayMonitor(settings: settingsStore, notifier: notifier)
        let sleepMonitor = SleepMonitor(settings: settingsStore, notifier: notifier)
        let controller = StatusItemController(
            settings: settingsStore, notifier: notifier, monitor: monitor, sleepMonitor: sleepMonitor)
        notifier.start()
        monitor.start()
        sleepMonitor.start()
        controller.start()
        self.settingsStore = settingsStore
        self.notifier = notifier
        self.monitor = monitor
        self.sleepMonitor = sleepMonitor
        self.statusController = controller
    }
}
