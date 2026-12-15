import Foundation
import MontssCore
import Observation

@MainActor
@Observable
final class SettingsStore {
    var settings: MontssSettings {
        didSet { save() }
    }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let pressureThresholdPercent = "pressureThresholdPercent"
        static let runawayCPUPercent = "runawayCPUPercent"
        static let runawayMinutes = "runawayMinutes"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let fallback = MontssSettings()
        settings = MontssSettings(
            pressureThresholdPercent: Self.loadDouble(
                Key.pressureThresholdPercent,
                from: defaults,
                fallback: fallback.pressureThresholdPercent
            ),
            runawayCPUPercent: Self.loadDouble(
                Key.runawayCPUPercent,
                from: defaults,
                fallback: fallback.runawayCPUPercent
            ),
            runawayMinutes: Self.loadDouble(
                Key.runawayMinutes,
                from: defaults,
                fallback: fallback.runawayMinutes
            )
        )
    }

    private func save() {
        defaults.set(settings.pressureThresholdPercent, forKey: Key.pressureThresholdPercent)
        defaults.set(settings.runawayCPUPercent, forKey: Key.runawayCPUPercent)
        defaults.set(settings.runawayMinutes, forKey: Key.runawayMinutes)
    }

    private static func loadDouble(_ key: String, from defaults: UserDefaults, fallback: Double) -> Double {
        guard let raw = defaults.object(forKey: key) else { return fallback }
        guard let value = raw as? Double else { fatalError("Bad setting \(key)") }
        return value
    }
}
