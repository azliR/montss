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

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.logger.error(
                        "Notification authorization failed: \(String(describing: error), privacy: .public)"
                    )
                    self.authorizationDenied = true
                } else if !granted {
                    self.logger.error("Notification authorization was not granted")
                    self.authorizationDenied = true
                }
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

    private func post(identifier: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        let logger = self.logger
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                logger.error(
                    "Failed to post notification \(identifier, privacy: .public): \(String(describing: error), privacy: .public)"
                )
            } else {
                logger.notice("Posted notification \(identifier, privacy: .public)")
            }
        }
    }
}
