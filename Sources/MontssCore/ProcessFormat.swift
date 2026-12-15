import Foundation

/// "12.3%" (per-core scale, may exceed 100); "?" when unknown.
public func formatCPUPercent(_ value: Double?) -> String {
    guard let value else { return "?" }
    return String(format: "%.1f%%", value)
}

/// Activity Monitor style ("1 GB", "512 MB"); "?" when unknown.
public func formatMemory(_ bytes: UInt64?) -> String {
    guard let bytes else { return "?" }
    return ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
}
