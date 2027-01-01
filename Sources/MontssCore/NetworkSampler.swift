import Darwin

/// Samples combined throughput of the physical interfaces through sysctl.
/// Not thread-safe: call `sample()` from one queue.
final class NetworkSampler {
    private var previous: (bytes: [String: InterfaceBytes], timeNs: UInt64)?

    /// nil on the first call (no baseline yet) and when the counters cannot be read.
    func sample() -> NetworkSpeed? {
        guard let bytes = readPhysicalInterfaceBytes() else {
            previous = nil
            return nil
        }
        // Keeps counting during sleep, so bytes moved in dark wakes are averaged over the real time.
        let now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
        defer { previous = (bytes, now) }
        guard let previous else { return nil }
        return networkSpeed(previous: previous.bytes, current: bytes, elapsedNs: now - previous.timeNs)
    }
}

/// Counters of the en* interfaces (Wi-Fi, Ethernet, USB tethering). VPN tunnels (utun*) and bridges are left out
/// because their traffic also passes through an en* interface and would count twice.
/// nil when the interface list or any counter cannot be read.
func readPhysicalInterfaceBytes() -> [String: InterfaceBytes]? {
    guard let list = if_nameindex() else { return nil }
    defer { if_freenameindex(list) }
    var result: [String: InterfaceBytes] = [:]
    var entry = list
    while entry.pointee.if_index != 0, let namePointer = entry.pointee.if_name {
        let name = String(cString: namePointer)
        if name.hasPrefix("en") {
            switch readInterfaceBytes(index: entry.pointee.if_index) {
            case .success(let bytes): result[name] = bytes
            case .failure(.gone): break
            case .failure(.unreadable): return nil
            }
        }
        entry += 1
    }
    return result
}

private enum InterfaceReadError: Error {
    /// Unplugged between listing and reading.
    case gone
    case unreadable
}

/// Uses IFMIB_IFDATA: NET_RT_IFLIST2 and getifaddrs report byte counters truncated to 32 bits.
private func readInterfaceBytes(index: UInt32) -> Result<InterfaceBytes, InterfaceReadError> {
    var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
    var data = ifmibdata()
    var size = MemoryLayout<ifmibdata>.size
    guard sysctl(&mib, UInt32(mib.count), &data, &size, nil, 0) == 0 else {
        return .failure(errno == ENOENT ? .gone : .unreadable)
    }
    guard size == MemoryLayout<ifmibdata>.size else { return .failure(.unreadable) }
    return .success(InterfaceBytes(received: data.ifmd_data.ifi_ibytes, sent: data.ifmd_data.ifi_obytes))
}
