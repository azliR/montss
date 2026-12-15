import AppKit
import MontssCore

/// Owns the menu bar item: samples every 2 s and renders "CPU n% · RAM n%" colored by memory pressure.
@MainActor
final class StatusItemController {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let sampler = SystemSampler()
    private let settings = MontssSettings()
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private var timer: DispatchSourceTimer?
    private var lastDrawn: DrawnState?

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

    /// Click behavior. Phase 2 replaces the menu with a popover here.
    private func configureInteraction() {
        let menu = NSMenu()
        let quit = NSMenuItem(title: "Quit Montss", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = .command
        menu.addItem(quit)
        statusItem.menu = menu
    }

    private func tick() {
        let snapshot = sampler.sample()
        let tier = alertTier(snapshot, thresholdPercent: settings.pressureThresholdPercent)
        let next = DrawnState(snapshot, tier: tier)
        // Each title change makes AppKit re-snapshot the status item (~20 ms), so skip small jitter.
        guard shouldRedraw(last: lastDrawn, next: next) else { return }
        lastDrawn = next
        let text = menuBarText(snapshot) + (next.hasPressure ? "" : " ?")
        render(text: text, tier: tier)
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
