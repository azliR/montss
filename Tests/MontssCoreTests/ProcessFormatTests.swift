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
}
