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

/// "<1m", "42m", "9h 10m", "2d 17h".
public func formatElapsed(_ seconds: TimeInterval) -> String {
    let minutes = Int(max(0, seconds) / 60)
    if minutes < 1 { return "<1m" }
    if minutes < 60 { return "\(minutes)m" }
    let hours = minutes / 60
    return hours < 24 ? "\(hours)h \(minutes % 60)m" : "\(hours / 24)d \(hours % 24)h"
}
