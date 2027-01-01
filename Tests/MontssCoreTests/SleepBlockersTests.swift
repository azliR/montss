import Foundation
import IOKit.pwr_mgt
import Testing

@testable import MontssCore

struct SleepBlockersTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func assertion(
        _ pid: Int, _ process: String, _ type: String, reason: String = "r", since: Date? = nil, level: Int = 255,
        onBehalfOf: Int? = nil
    ) -> [String: Any] {
        var result: [String: Any] = [
            "AssertPID": pid, "Process Name": process, "AssertType": type, "AssertName": reason, "AssertLevel": level,
        ]
        result["AssertStartWhen"] = since
        result["AssertionOnBehalfOfPID"] = onBehalfOf
        return result
    }

    @Test func groupsByProcessAndPutsDisplayBlockersFirst() {
        let result = sleepBlockers(
            assertions: [
                assertion(1, "Aibo", "PreventUserIdleSystemSleep", since: t0),
                assertion(2, "Chrome", "NoIdleSleepAssertion", reason: "Playing audio", since: t0 + 20),
                assertion(2, "Chrome", "NoDisplaySleepAssertion", reason: "Capturing", since: t0 + 10),
            ],
            processName: { _ in nil }
        )
        #expect(
            result == [
                SleepBlocker(
                    pid: 2, name: "Chrome", keepsDisplayOn: true, reasons: ["Capturing", "Playing audio"],
                    since: t0 + 10),
                SleepBlocker(pid: 1, name: "Aibo", keepsDisplayOn: false, reasons: ["r"], since: t0),
            ]
        )
    }

    @Test func ignoresUserActivityReleasedAssertionsAndPowerd() {
        let result = sleepBlockers(
            assertions: [
                assertion(1, "WindowServer", "UserIsActive"),
                assertion(2, "Chrome", "PreventUserIdleDisplaySleep", level: 0),
                assertion(3, "powerd", "PreventUserIdleSystemSleep"),
                assertion(3, "powerd", "ExternalMedia"),
            ],
            processName: { _ in nil }
        )
        #expect(result.isEmpty)
    }

    @Test func namesTheProcessAnAssertionIsHeldFor() {
        let result = sleepBlockers(
            assertions: [
                assertion(1, "caffeinate", "PreventUserIdleDisplaySleep", onBehalfOf: 9),
                assertion(2, "zoom", "PreventUserIdleDisplaySleep", onBehalfOf: 2),
            ],
            processName: { $0 == 9 ? "node" : nil }
        )
        #expect(Set(result.map(\.label)) == ["caffeinate for node", "zoom"])
    }

    @Test func readsARealAssertion() throws {
        var id = IOPMAssertionID(0)
        let rc = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "montss test" as CFString, &id)
        try #require(rc == kIOReturnSuccess)
        defer { IOPMAssertionRelease(id) }
        let own = try #require(readSleepBlockers()).first { $0.pid == getpid() }
        #expect(own?.keepsDisplayOn == true)
        #expect(own?.reasons.contains("montss test") == true)
        #expect(own?.since != nil)
    }
}

struct LockAlertPolicyTests {
    private let chrome = SleepBlocker(pid: 1, name: "Chrome", keepsDisplayOn: true)
    private let aibo = SleepBlocker(pid: 2, name: "Aibo", keepsDisplayOn: false)

    /// #expect cannot call mutating members directly.
    private func alerts(_ policy: inout LockAlertPolicy, _ blockers: [SleepBlocker], asleep: Bool = false) -> [pid_t] {
        policy.blockersToAlert(blockers, displayAsleep: asleep).map(\.pid)
    }

    @Test func silentWhileUnlocked() {
        var policy = LockAlertPolicy()
        #expect(alerts(&policy, [chrome]) == [])
    }

    @Test func alertsOncePerLockAndOnlyForTheDisplay() {
        var policy = LockAlertPolicy()
        policy.screenLocked()
        #expect(alerts(&policy, [chrome, aibo]) == [1])
        #expect(alerts(&policy, [chrome, aibo]) == [])
        policy.screenUnlocked()
        policy.screenLocked()
        #expect(alerts(&policy, [chrome]) == [1])
    }

    @Test func restartedHelperDoesNotAlertAgainButANewAppDoes() {
        var policy = LockAlertPolicy()
        policy.screenLocked()
        #expect(alerts(&policy, [chrome]) == [1])
        let restarted = SleepBlocker(pid: 7, name: "Chrome", keepsDisplayOn: true)
        let zoom = SleepBlocker(pid: 8, name: "zoom", keepsDisplayOn: true)
        #expect(alerts(&policy, [restarted, zoom]) == [8])
    }

    @Test func waitsUntilTheDisplayIsOn() {
        var policy = LockAlertPolicy()
        policy.screenLocked()
        #expect(alerts(&policy, [chrome], asleep: true) == [])
        #expect(alerts(&policy, [chrome]) == [1])
    }
}
