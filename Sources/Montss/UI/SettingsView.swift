import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var store: SettingsStore
    let notifier: Notifier
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Memory pressure") {
                Stepper(value: $store.settings.pressureThresholdPercent, in: 50...95, step: 5) {
                    Text(verbatim: "Warn at \(Int(store.settings.pressureThresholdPercent))% memory pressure")
                }
                Text("The menu bar turns yellow 10 points earlier and red at this value.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Runaway processes") {
                Stepper(value: $store.settings.runawayCPUPercent, in: 50...400, step: 10) {
                    Text(verbatim: "Flag above \(Int(store.settings.runawayCPUPercent))% CPU")
                }
                Text("100% is one full core.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Stepper(value: $store.settings.runawayMinutes, in: 1...60, step: 1) {
                    Text(verbatim: "Sustained for \(Int(store.settings.runawayMinutes)) min")
                }
                Text("Checked every 30 seconds. Montss never quits a process on its own.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Screen lock") {
                Toggle("Warn if an app keeps the screen on after locking", isOn: $store.settings.warnOnLock)
                Toggle("Play an alarm sound", isOn: $store.settings.lockAlarmSound)
                    .disabled(!store.settings.warnOnLock)
            }
            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                if SMAppService.mainApp.status == .requiresApproval {
                    Text("Approve Montss in System Settings › General › Login Items.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if notifier.authorizationDenied {
                    Text("Notifications are off for Montss. Turn them on in System Settings › Notifications.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 580)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        // The catch below resets the toggle, which re-enters here; skip when nothing would change.
        guard on != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Could not change launch at login: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

@MainActor
final class SettingsWindowController {
    private let store: SettingsStore
    private let notifier: Notifier
    private var window: NSWindow?

    init(store: SettingsStore, notifier: Notifier) {
        self.store = store
        self.notifier = notifier
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentViewController: NSHostingController(
                    rootView: SettingsView(store: store, notifier: notifier)
                )
            )
            window.title = "Montss Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
