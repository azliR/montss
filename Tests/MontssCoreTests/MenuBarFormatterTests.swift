import Testing

@testable import MontssCore

private func snap(
    cpu: Double = 0,
    mem: Double = 0,
    pressure: Double? = nil,
    level: PressureLevel? = nil
) -> SystemSnapshot {
    SystemSnapshot(
        cpuPercent: cpu,
        memUsedBytes: 0,
        memTotalBytes: 1,
        memUsedPercent: mem,
        pressurePercent: pressure,
        pressureLevel: level
    )
}

struct MenuBarFormatterTests {
    @Test func formatsRoundedIntegers() {
        #expect(menuBarText(snap(cpu: 23.4, mem: 70.6)) == "CPU 23% \u{00B7} RAM 71%")
        #expect(menuBarText(snap(cpu: 0, mem: 100)) == "CPU 0% · RAM 100%")
    }

    @Test(
        arguments: [
            (Double?.none, PressureLevel?.none, AlertTier.normal),
            (nil, .normal, .normal),
            (nil, .warning, .warning),
            (nil, .critical, .critical),
            (69.9, .normal, .normal),
            (70, .normal, .warning),
            (79.9, nil, .warning),
            (80, .normal, .critical),
            (95, .warning, .critical),
            (10, .critical, .critical),
            (10, .warning, .warning),
        ] as [(Double?, PressureLevel?, AlertTier)]
    )
    func alertTierTable(pressure: Double?, level: PressureLevel?, expected: AlertTier) {
        #expect(alertTier(snap(pressure: pressure, level: level), thresholdPercent: 80) == expected)
    }

    @Test func kernelLevelMapping() {
        #expect(pressureLevel(fromKernel: 1) == .normal)
        #expect(pressureLevel(fromKernel: 2) == .warning)
        #expect(pressureLevel(fromKernel: 4) == .critical)
        #expect(pressureLevel(fromKernel: 0) == nil)
    }
}
