import Foundation
import Testing

@testable import MontssCore

struct ProcessFormatTests {
    @Test func formatsCPUPercent() {
        #expect(formatCPUPercent(nil) == "?")
        #expect(formatCPUPercent(0) == "0.0%")
        #expect(formatCPUPercent(12.345) == "12.3%")
        #expect(formatCPUPercent(412.0) == "412.0%")
    }

    @Test func formatsMemory() {
        #expect(formatMemory(nil) == "?")
        let oneGB: UInt64 = 1_073_741_824
        let halfGB: UInt64 = 536_870_912
        #expect(
            formatMemory(oneGB)
                == ByteCountFormatter.string(fromByteCount: Int64(oneGB), countStyle: .memory)
        )
        #expect(
            formatMemory(halfGB)
                == ByteCountFormatter.string(fromByteCount: Int64(halfGB), countStyle: .memory)
        )
    }

    @Test func elapsed() {
        #expect(formatElapsed(-5) == "<1m")
        #expect(formatElapsed(59) == "<1m")
        #expect(formatElapsed(42 * 60) == "42m")
        #expect(formatElapsed(9 * 3600 + 10 * 60) == "9h 10m")
        #expect(formatElapsed(65 * 3600) == "2d 17h")
    }
}
