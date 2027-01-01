import Foundation
import IOKit.pwr_mgt

/// A process holding power assertions that stop the display or the Mac from idle sleeping.
public struct SleepBlocker: Sendable, Equatable, Identifiable {
    public let pid: pid_t
    /// nil when powerd did not report a name.
    public let name: String?
    /// Set when the assertion was taken for another process (caffeinate -w, coreaudiod playing for a browser).
    public let beneficiaryPID: pid_t?
    public let beneficiaryName: String?
    /// True when it keeps the screen on; false when it only keeps the Mac awake.
    public let keepsDisplayOn: Bool
    /// The app's own descriptions, e.g. "Playing video", sorted and without duplicates.
    public let reasons: [String]
    /// When the oldest assertion was taken.
    public let since: Date?

    public var id: String { "\(pid)-\(beneficiaryPID ?? 0)" }

    /// "Google Chrome", or "caffeinate for node".
    public var label: String {
        let owner = name ?? "?"
        guard beneficiaryPID != nil else { return owner }
        return "\(owner) for \(beneficiaryName ?? "?")"
    }

    public init(
        pid: pid_t, name: String?, beneficiaryPID: pid_t? = nil, beneficiaryName: String? = nil,
        keepsDisplayOn: Bool, reasons: [String] = [], since: Date? = nil
    ) {
        self.pid = pid
        self.name = name
        self.beneficiaryPID = beneficiaryPID
        self.beneficiaryName = beneficiaryName
        self.keepsDisplayOn = keepsDisplayOn
        self.reasons = reasons
        self.since = since
    }
}

/// Reads all power assertions from powerd (same source as `pmset -g assertions`). One IPC call; keep it off the
/// main thread. nil when powerd could not be read.
public func readSleepBlockers() -> [SleepBlocker]? {
    var raw: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
        let assertions = raw?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
    else { return nil }
    return sleepBlockers(assertions: assertions.values.flatMap { $0 }) { pid in
        // The path's file name first: p_comm is cut at 16 characters.
        readExecutablePath(pid: pid).map { ($0 as NSString).lastPathComponent } ?? readKernelProcInfo(pid: pid)?.comm
    }
}

/// Groups raw assertion dictionaries by owner and beneficiary; processes that keep the screen on come first, then
/// the longest running.
func sleepBlockers(assertions: [[String: Any]], processName: (pid_t) -> String?) -> [SleepBlocker] {
    struct Key: Hashable {
        let pid: pid_t
        let beneficiary: pid_t?
    }
    struct Group {
        var name: String?
        var keepsDisplayOn = false
        var reasons: Set<String> = []
        var since: Date?
    }
    let displayTypes: Set<String> = [
        kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep,
    ]
    let systemTypes: Set<String> = [
        kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypeNoIdleSleep,
        kIOPMAssertionTypePreventSystemSleep,
    ]

    var groups: [Key: Group] = [:]
    for assertion in assertions {
        guard let pid = (assertion["AssertPID"] as? NSNumber)?.int32Value,
            let type = assertion[kIOPMAssertionTypeKey] as? String,
            displayTypes.contains(type) || systemTypes.contains(type),
            (assertion[kIOPMAssertionLevelKey] as? NSNumber)?.intValue != Int(kIOPMAssertionLevelOff)
        else { continue }
        let name = assertion["Process Name"] as? String
        // powerd holds one of these whenever the screen is on: a consequence, not a cause.
        if name == "powerd" { continue }

        let beneficiary = (assertion["AssertionOnBehalfOfPID"] as? NSNumber)?.int32Value
        let key = Key(pid: pid, beneficiary: beneficiary == pid ? nil : beneficiary)
        var group = groups[key] ?? Group()
        group.name = name
        if displayTypes.contains(type) { group.keepsDisplayOn = true }
        if let reason = assertion[kIOPMAssertionNameKey] as? String, !reason.isEmpty { group.reasons.insert(reason) }
        if let start = assertion["AssertStartWhen"] as? Date { group.since = min(group.since ?? start, start) }
        groups[key] = group
    }

    return groups.map { key, group in
        SleepBlocker(
            pid: key.pid,
            name: group.name,
            beneficiaryPID: key.beneficiary,
            beneficiaryName: key.beneficiary.flatMap(processName),
            keepsDisplayOn: group.keepsDisplayOn,
            reasons: group.reasons.sorted(),
            since: group.since
        )
    }
    .sorted {
        if $0.keepsDisplayOn != $1.keepsDisplayOn { return $0.keepsDisplayOn }
        let (a, b) = ($0.since ?? .distantFuture, $1.since ?? .distantFuture)
        return a != b ? a < b : $0.id < $1.id
    }
}

/// Decides which apps to warn about while the screen is locked: each one that keeps the screen on, once per lock.
public struct LockAlertPolicy: Sendable {
    /// Labels, not PIDs: helpers like caffeinate are often restarted and must not sound the alarm all night.
    private var alerted: Set<String>?

    public init() {}

    public var isLocked: Bool { alerted != nil }

    public mutating func screenLocked() {
        if alerted == nil { alerted = [] }
    }

    public mutating func screenUnlocked() {
        alerted = nil
    }

    /// Nothing is reported while the display is asleep (it is not being kept on); it is reported if the display
    /// comes back on during the same lock.
    public mutating func blockersToAlert(_ blockers: [SleepBlocker], displayAsleep: Bool) -> [SleepBlocker] {
        guard var alerted, !displayAsleep else { return [] }
        let new = blockers.filter { $0.keepsDisplayOn && alerted.insert($0.label).inserted }
        self.alerted = alerted
        return new
    }
}
