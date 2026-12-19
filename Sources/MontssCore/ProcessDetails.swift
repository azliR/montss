import Darwin
import Foundation

/// What a process was launched with. Only readable for the current user's processes.
public struct ProcessLaunchInfo: Sendable, Equatable {
    /// Full executable path; nil when the kernel would not report it.
    public let executablePath: String?
    /// argv, including argv[0]; nil when not readable (another user's process, or it exited).
    public let arguments: [String]?
    /// Current working directory; nil when not readable.
    public let workingDirectory: String?

    public init(executablePath: String?, arguments: [String]?, workingDirectory: String?) {
        self.executablePath = executablePath
        self.arguments = arguments
        self.workingDirectory = workingDirectory
    }
}

/// Reads path, argv and cwd through sysctl/libproc (no shell-outs). A few syscalls; call per process on demand.
public func readLaunchInfo(pid: pid_t) -> ProcessLaunchInfo {
    let args = readProcArgs(pid: pid)
    return ProcessLaunchInfo(
        executablePath: readExecutablePath(pid: pid) ?? args?.executable,
        arguments: args?.arguments,
        workingDirectory: readWorkingDirectory(pid: pid)
    )
}

/// Full executable path, or nil when the process is gone or not readable.
public func readExecutablePath(pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else { return nil }
    return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
}

private func readWorkingDirectory(pid: pid_t) -> String? {
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
    let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    return path.isEmpty ? nil : path
}

private func readProcArgs(pid: pid_t) -> (executable: String, arguments: [String])? {
    var argMax: Int32 = 0
    var argMaxSize = MemoryLayout<Int32>.size
    var argMaxMib: [Int32] = [CTL_KERN, KERN_ARGMAX]
    guard sysctl(&argMaxMib, 2, &argMax, &argMaxSize, nil, 0) == 0, argMax > 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: Int(argMax))
    var size = buffer.count
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
    return parseProcArgs(Array(buffer.prefix(size)))
}

/// Parses a KERN_PROCARGS2 buffer: Int32 argc, executable path, NUL padding, then argc NUL-terminated strings
/// (the environment follows and is ignored). nil when malformed.
func parseProcArgs(_ bytes: [UInt8]) -> (executable: String, arguments: [String])? {
    let intSize = MemoryLayout<Int32>.size
    guard bytes.count > intSize else { return nil }
    let argc = bytes.prefix(intSize).withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
    guard argc >= 0 else { return nil }
    var index = intSize
    func readString() -> String? {
        guard let end = bytes[index...].firstIndex(of: 0) else { return nil }
        let value = String(decoding: bytes[index..<end], as: UTF8.self)
        index = end + 1
        return value
    }
    guard let executable = readString() else { return nil }
    while index < bytes.count && bytes[index] == 0 { index += 1 }
    var arguments: [String] = []
    for _ in 0..<argc {
        guard index < bytes.count, let arg = readString() else { return nil }
        arguments.append(arg)
    }
    return (executable, arguments)
}

/// Process names that say little on their own: the script or project they run is what identifies them.
public func isGenericRuntime(_ name: String) -> Bool {
    let lower = name.lowercased()
    let exact: Set<String> = [
        "bun", "node", "deno", "ruby", "java", "perl", "php", "bash", "sh", "zsh", "fish", "uv", "uvx",
    ]
    return exact.contains(lower) || lower.hasPrefix("python")
}

/// Short label for a generic runtime, e.g. "montss · run dev" for `bun run dev` started in .../montss.
/// Paths shorten to a file name or the npm package they live in. nil when there is nothing to add.
public func commandHint(arguments: [String], workingDirectory: String?) -> String? {
    let shown = arguments.dropFirst().filter { !$0.hasPrefix("-") }.prefix(3).map(shortenArgument)
    var parts: [String] = []
    if let workingDirectory, workingDirectory != "/" {
        let folder = (workingDirectory as NSString).lastPathComponent
        if folder != NSUserName() { parts.append(folder) }
    }
    if !shown.isEmpty { parts.append(shown.joined(separator: " ")) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
}

/// ".../node_modules/@scope/pkg/dist/cli.js" → "@scope/pkg"; ".../node_modules/.bin/vite" → "vite";
/// "/a/b/server.ts" → "server.ts"; anything without a slash is kept.
func shortenArgument(_ arg: String) -> String {
    guard arg.contains("/") else { return arg }
    let components = arg.split(separator: "/").map(String.init)
    if let i = components.lastIndex(of: "node_modules"), i + 1 < components.count {
        let next = components[i + 1]
        if next == ".bin", i + 2 < components.count { return components[i + 2] }
        if next.hasPrefix("@"), i + 2 < components.count { return next + "/" + components[i + 2] }
        return next
    }
    return components.last ?? arg
}
