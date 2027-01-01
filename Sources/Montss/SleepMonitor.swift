import AppKit
import MontssCore
import Observation
import os

/// Tracks which apps keep the screen or the Mac awake. Reads powerd only while the popover is open or the screen is
/// locked; on lock it warns about apps that will keep the screen on.
@MainActor
@Observable
final class SleepMonitor: NSObject {
    /// nil when powerd could not be read.
    private(set) var blockers: [SleepBlocker]? = []

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let notifier: Notifier
    @ObservationIgnored private let queue = DispatchQueue(label: "local.montss.sleep-scan", qos: .utility)
    @ObservationIgnored private let logger = Logger(subsystem: "local.montss", category: "sleep")
    @ObservationIgnored private var policy = LockAlertPolicy()
    @ObservationIgnored private var isPopoverOpen = false
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private var alarm: NSSound?

    init(settings: SettingsStore, notifier: Notifier) {
        self.settings = settings
        self.notifier = notifier
    }

    func start() {
        // AppKit suspends distributed notifications for inactive apps, which a menu bar app nearly always is.
        let center = DistributedNotificationCenter.default()
        center.addObserver(
            self, selector: #selector(screenLocked), name: Notification.Name("com.apple.screenIsLocked"), object: nil,
            suspensionBehavior: .deliverImmediately)
        center.addObserver(
            self, selector: #selector(screenUnlocked), name: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil, suspensionBehavior: .deliverImmediately)
    }

    func popoverOpened() {
        isPopoverOpen = true
        scanNow()
        reschedule()
    }

    func popoverClosed() {
        isPopoverOpen = false
        reschedule()
    }

    @objc func screenLocked() {
        policy.screenLocked()
        reschedule()
    }

    @objc func screenUnlocked() {
        policy.screenUnlocked()
        stopAlarm()
        reschedule()
    }

    private func reschedule() {
        timer?.cancel()
        timer = nil
        guard isPopoverOpen || policy.isLocked else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        // Soon after locking, so the user is still nearby, but late enough for apps that let go on lock.
        timer.schedule(
            deadline: .now() + 2, repeating: .seconds(policy.isLocked ? 30 : 5), leeway: .milliseconds(500))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scanNow() }
        }
        timer.resume()
        self.timer = timer
    }

    private func scanNow() {
        queue.async {
            let blockers = readSleepBlockers()
            Task { @MainActor in self.apply(blockers) }
        }
    }

    private func apply(_ blockers: [SleepBlocker]?) {
        if blockers != self.blockers { self.blockers = blockers }
        guard let blockers else {
            logger.error("Could not read power assertions")
            return
        }
        guard settings.settings.warnOnLock else { return }
        let displayAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        let new = policy.blockersToAlert(blockers, displayAsleep: displayAsleep)
        guard !new.isEmpty else { return }
        notifier.postScreenKeptOn(new)
        if settings.settings.lockAlarmSound { playAlarm() }
    }

    /// Played by the app, not by the notification, so it is also heard when notifications are off or in a Focus.
    private func playAlarm() {
        stopAlarm()
        guard let sound = NSSound(named: "Sosumi") else {
            logger.error("Alarm sound not found")
            return
        }
        sound.loops = true
        guard sound.play() else {
            logger.error("Could not play the alarm sound")
            return
        }
        alarm = sound
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            MainActor.assumeIsolated { self?.stopAlarm() }
        }
    }

    private func stopAlarm() {
        alarm?.stop()
        alarm = nil
    }
}
