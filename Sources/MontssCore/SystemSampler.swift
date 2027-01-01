import Darwin

/// Samples system-wide CPU, memory, memory pressure and network speed through Mach and sysctl APIs (no shell-outs).
/// Not thread-safe: call `sample()` from one queue.
public final class SystemSampler {
    private var previousTicks: [CPUTicks] = []
    private let networkSampler = NetworkSampler()
    private let host = mach_host_self()
    private let pageSize: UInt64
    private let memTotalBytes: UInt64

    public init() {
        // host_page_size reports the kernel page size (same value as vm_kernel_page_size, which Swift 6 rejects
        // as a non-Sendable global).
        var size: vm_size_t = 0
        let kr = host_page_size(host, &size)
        guard kr == KERN_SUCCESS, size > 0 else {
            fatalError("host_page_size failed: \(kr)")
        }
        pageSize = UInt64(size)
        guard let total = sysctlValue(UInt64.self, "hw.memsize"), total > 0 else {
            fatalError("sysctl hw.memsize failed; cannot compute memory usage")
        }
        memTotalBytes = total
    }

    public func sample() -> SystemSnapshot {
        let cpu: Double
        if let ticks = readCPUTicks() {
            cpu = previousTicks.isEmpty ? 0 : cpuUsagePercent(previous: previousTicks, current: ticks)
            previousTicks = ticks
        } else {
            fatalError("host_processor_info failed")
        }

        let used = readMemUsedBytes()
        let pressureFree = sysctlValue(Int32.self, "kern.memorystatus_level")
        let levelRaw = sysctlValue(Int32.self, "kern.memorystatus_vm_pressure_level")

        return SystemSnapshot(
            cpuPercent: cpu,
            memUsedBytes: used,
            memTotalBytes: memTotalBytes,
            memUsedPercent: min(Double(used) / Double(memTotalBytes) * 100, 100),
            pressurePercent: pressureFree.map { 100 - Double($0) },
            pressureLevel: levelRaw.flatMap(pressureLevel(fromKernel:)),
            network: networkSampler.sample()
        )
    }

    private func readCPUTicks() -> [CPUTicks]? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let kr = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard kr == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(UInt(bitPattern: info)),
                vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            )
        }
        let stride = Int(CPU_STATE_MAX)
        var result: [CPUTicks] = []
        result.reserveCapacity(Int(cpuCount))
        for core in 0..<Int(cpuCount) {
            let base = core * stride
            // Ticks are 32-bit unsigned counters stored as integer_t.
            func tick(_ state: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[base + Int(state)])) }
            result.append(
                CPUTicks(
                    user: tick(CPU_STATE_USER),
                    system: tick(CPU_STATE_SYSTEM),
                    idle: tick(CPU_STATE_IDLE),
                    nice: tick(CPU_STATE_NICE)
                )
            )
        }
        return result
    }

    private func readMemUsedBytes() -> UInt64 {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else {
            fatalError("host_statistics64(HOST_VM_INFO64) failed: \(kr)")
        }
        // Activity Monitor "Memory Used" = App Memory + Wired + Compressed.
        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let appPages = internalPages > purgeable ? internalPages - purgeable : 0
        let pages = appPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return pages * pageSize
    }
}

/// Maps kern.memorystatus_vm_pressure_level (1 normal, 2 warning, 4 critical). Unknown values map to nil.
func pressureLevel(fromKernel raw: Int32) -> PressureLevel? {
    switch raw {
    case 1: .normal
    case 2: .warning
    case 4: .critical
    default: nil
    }
}

private func sysctlValue<T: FixedWidthInteger>(_: T.Type, _ name: String) -> T? {
    var value: T = 0
    var size = MemoryLayout<T>.size
    guard sysctlbyname(name, &value, &size, nil, 0) == 0, size == MemoryLayout<T>.size else { return nil }
    return value
}
