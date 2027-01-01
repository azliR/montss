import Testing

@testable import MontssCore

struct SystemSamplerTests {
    @Test func samplesTwice() {
        let sampler = SystemSampler()
        let first = sampler.sample()
        #expect(first.cpuPercent == 0)
        #expect(first.network == nil)
        let second = sampler.sample()
        #expect(second.network != nil)
        for s in [first, second] {
            #expect(s.memTotalBytes > 0)
            #expect(s.memUsedBytes > 0 && s.memUsedBytes <= s.memTotalBytes)
            #expect((0...100).contains(s.cpuPercent))
            #expect((0...100).contains(s.memUsedPercent))
        }
    }
}
