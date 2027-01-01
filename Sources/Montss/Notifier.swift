import Foundation
import MontssCore
import Observation
import UserNotifications
import os

@MainActor
@Observable
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private(set) var authorizationDenied = false
    @ObservationIgnored private nonisolated let logger = Logger(subsystem: "local.montss", category: "notifications")

    /// Uses the async API: the SDK calls completion handlers on a background queue, and a closure written here
    /// would be inferred @MainActor under SDKs without @Sendable annotations, which traps at runtime.
    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        Task {
            do {
                if try await !center.requestAuthorization(options: [.alert, .sound]) {
                    logger.error("Notification authorization was not granted")
                    authorizationDenied = true
                }
            } catch {
                logger.error("Notification authorization failed: \(String(describing: error), privacy: .public)")
                authorizationDenied = true
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func postPressure(pressurePercent: Double?) {
        let body: String
        if let percent = pressurePercent {
            body = "Memory pressure is at \(Int(percent.rounded()))%. Close some apps before macOS starts to freeze."
        } else {
            body = "macOS reports critical memory pressure. Close some apps before macOS starts to freeze."
        }
        post(
            identifier: "pressure",
            title: "Memory pressure is critical",
            body: body
        )
    }

    func postRunaway(_ finding: RunawayFinding, cpuThreshold: Double, minutes: Double) {
        let title =
            finding.kind == .orphanedRunaway
            ? "Orphaned runaway: \(finding.name)"
            : "Runaway process: \(finding.name)"
        let minutesText = String(format: "%g", minutes)
        let body =
            "\(finding.name) (PID \(finding.pid)) has used over \(Int(cpuThreshold.rounded()))% CPU for \(minutesText) min. Open Montss to inspect it."
        let identifier = "runaway-\(finding.pid)-\(finding.startTime?.timeIntervalSince1970 ?? 0)"
        post(identifier: identifier, title: title, body: body)
    }

    /// Silent: SleepMonitor plays its own alarm.
    func postScreenKeptOn(_ blockers: [SleepBlocker]) {
        let names = blockers.map(\.label).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        post(
            identifier: "screen-kept-on-\(UUID().uuidString)",
            title: "The screen will stay on",
            body: "\(names) \(blockers.count == 1 ? "is" : "are") keeping the screen on while it is locked.",
            sound: nil
        )
    }

    private func post(identifier: String, title: String, body: String, sound: UNNotificationSound? = .default) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = sound
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        Task {
            do {
                try await UNUserNotificationCenter.current().add(request)
                logger.notice("Posted notification \(identifier, privacy: .public)")
            } catch {
                logger.error(
                    "Failed to post notification \(identifier, privacy: .public): \(String(describing: error), privacy: .public)"
                )
            }
        }
    }
}
