import Darwin
import Foundation

public enum ProcessNetworkState: Equatable, Sendable {
    /// No baseline yet.
    case measuring
    /// Processes missing here had no traffic, except other users' processes, which macOS does not report.
    case ready([pid_t: ProcessNetworkUsage])
    case unavailable(String)
}

/// Per-process traffic from Apple's private NetworkStatistics framework; macOS has no public API for it.
/// Without an Apple-only entitlement it reports the current user's processes only. Loopback is left out.
/// Use only from the queue passed to `init`, which also receives the framework's callbacks.
public final class ProcessNetworkReader: @unchecked Sendable {
    private typealias Pointer = UnsafeMutableRawPointer
    private typealias DictionaryBlock = @convention(block) (CFDictionary) -> Void
    private typealias VoidBlock = @convention(block) () -> Void
    private typealias SourceBlock = @convention(block) (Pointer, Pointer?) -> Void
    private typealias Create = @convention(c) (CFAllocator?, DispatchQueue, @escaping SourceBlock) -> Pointer?
    private typealias ManagerCall = @convention(c) (Pointer) -> Void
    private typealias QueryAll = @convention(c) (Pointer, @escaping VoidBlock) -> Void
    private typealias SetDictionaryBlock = @convention(c) (Pointer, @escaping DictionaryBlock) -> Void
    private typealias SetVoidBlock = @convention(c) (Pointer, @escaping VoidBlock) -> Void

    private struct Functions {
        let create: Create
        let destroy: ManagerCall
        let addTCP: ManagerCall
        let addUDP: ManagerCall
        let queryAll: QueryAll
        let queryDescription: ManagerCall
        let setDescription: SetDictionaryBlock
        let setCounts: SetDictionaryBlock
        let setRemoved: SetVoidBlock
    }

    private let queue: DispatchQueue
    private var functions: Functions?
    private var manager: Pointer?
    private var ledger = ProcessNetworkLedger<Pointer>()
    private var failure: String?
    private var queryPending = false

    public init(queue: DispatchQueue) {
        self.queue = queue
    }

    /// Starts on the first call. Delivers on the queue; a query still unanswered by the next call is reported.
    public func sample(_ deliver: @escaping @Sendable (ProcessNetworkState) -> Void) {
        if manager == nil, failure == nil { start() }
        if let failure { return deliver(.unavailable(failure)) }
        guard let manager, let functions else { return }
        guard !queryPending else { return deliver(.unavailable("macOS did not answer the network query")) }
        queryPending = true
        functions.queryAll(manager) { [weak self] in
            guard let self, self.manager != nil else { return }
            queryPending = false
            let usage = ledger.finishSweep(nowNs: clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW))
            if let failure {
                deliver(.unavailable(failure))
            } else {
                deliver(usage.map(ProcessNetworkState.ready) ?? .measuring)
            }
        }
    }

    public func stop() {
        if let manager { functions?.destroy(manager) }
        manager = nil
    }

    private func start() {
        guard let functions = Self.loadFunctions() else {
            failure = "NetworkStatistics could not be loaded"
            return
        }
        self.functions = functions
        manager = functions.create(nil, queue) { [weak self] source, _ in self?.track(source, functions) }
        guard let manager else {
            failure = "NetworkStatistics could not be started"
            return
        }
        functions.addTCP(manager)
        functions.addUDP(manager)
    }

    private func track(_ source: Pointer, _ functions: Functions) {
        functions.setCounts(source) { [weak self] in self?.record(source, $0 as NSDictionary) }
        // The final counts arrive before this, so short connections are still counted.
        functions.setRemoved(source) { [weak self] in self?.ledger.remove(source: source) }
        // Counts of a new connection carry pid 0 and no loopback flag until its description has been fetched.
        functions.setDescription(source) { _ in }
        functions.queryDescription(source)
    }

    private func record(_ source: Pointer, _ values: NSDictionary) {
        if values["ifLoopback"] != nil { return }
        guard let pid = values["processID"] as? NSNumber,
            let received = values["rxBytes"] as? NSNumber,
            let sent = values["txBytes"] as? NSNumber
        else {
            failure = "NetworkStatistics returned an unknown format"
            return
        }
        ledger.update(
            source: source,
            pid: pid.int32Value,
            bytes: InterfaceBytes(received: received.uint64Value, sent: sent.uint64Value)
        )
    }

    private static func loadFunctions() -> Functions? {
        let path = "/System/Library/PrivateFrameworks/NetworkStatistics.framework/NetworkStatistics"
        guard let handle = dlopen(path, RTLD_LAZY) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }
        guard let create = symbol("NStatManagerCreate", Create.self),
            let destroy = symbol("NStatManagerDestroy", ManagerCall.self),
            let addTCP = symbol("NStatManagerAddAllTCP", ManagerCall.self),
            let addUDP = symbol("NStatManagerAddAllUDP", ManagerCall.self),
            let queryAll = symbol("NStatManagerQueryAllSources", QueryAll.self),
            let queryDescription = symbol("NStatSourceQueryDescription", ManagerCall.self),
            let setDescription = symbol("NStatSourceSetDescriptionBlock", SetDictionaryBlock.self),
            let setCounts = symbol("NStatSourceSetCountsBlock", SetDictionaryBlock.self),
            let setRemoved = symbol("NStatSourceSetRemovedBlock", SetVoidBlock.self)
        else { return nil }
        return Functions(
            create: create,
            destroy: destroy,
            addTCP: addTCP,
            addUDP: addUDP,
            queryAll: queryAll,
            queryDescription: queryDescription,
            setDescription: setDescription,
            setCounts: setCounts,
            setRemoved: setRemoved
        )
    }
}
