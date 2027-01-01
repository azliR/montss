import Testing

@testable import MontssCore

private func bytes(_ received: UInt64, _ sent: UInt64) -> InterfaceBytes {
    InterfaceBytes(received: received, sent: sent)
}

struct NetworkMathTests {
    @Test func sumsInterfacesOverElapsedTime() {
        let speed = networkSpeed(
            previous: ["en0": bytes(1_000, 100), "en1": bytes(0, 0)],
            current: ["en0": bytes(5_000, 300), "en1": bytes(2_000, 200)],
            elapsedNs: 2_000_000_000
        )
        #expect(speed == NetworkSpeed(downloadBytesPerSecond: 3_000, uploadBytesPerSecond: 200))
    }

    @Test func skipsNewRemovedAndResetInterfaces() {
        let speed = networkSpeed(
            previous: ["en0": bytes(0, 0), "en5": bytes(9_000, 9_000), "en6": bytes(1, 1)],
            current: ["en0": bytes(1_000, 500), "en5": bytes(10, 10), "en7": bytes(7_000, 7_000)],
            elapsedNs: 1_000_000_000
        )
        #expect(speed == NetworkSpeed(downloadBytesPerSecond: 1_000, uploadBytesPerSecond: 500))
    }

    @Test func noElapsedTimeIsUnknown() {
        #expect(networkSpeed(previous: [:], current: [:], elapsedNs: 0) == nil)
    }
}
