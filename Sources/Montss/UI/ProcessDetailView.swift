import AppKit
import MontssCore
import SwiftUI

/// Detail page for one process, shown in place of the list. Values stay live while it is open.
struct ProcessDetailView: View {
    let detail: ProcessDetail
    let canQuit: Bool
    let onBack: () -> Void
    let onShowParent: () -> Void
    let onForceQuit: () -> Void
    @State private var confirming = false

    private var sample: ProcessSample { detail.sample }
    private var launch: ProcessLaunchInfo { detail.launch }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    stats
                    textBlock("Command", commandLine, monospaced: true)
                    textBlock("Executable", launch.executablePath, monospaced: false)
                    textBlock("Working directory", launch.workingDirectory, monospaced: false)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Label("Processes", systemImage: "chevron.left")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.escape, modifiers: [])
            Spacer()
            if detail.exited {
                Text("Exited")
                    .font(.caption)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.2), in: Capsule())
            }
        }
        .padding(12)
        .overlay {
            Text(sample.name)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 110)
        }
    }

    private var stats: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            row("PID", String(sample.pid))
            GridRow {
                label("Parent")
                HStack(spacing: 6) {
                    Text(verbatim: "\(detail.parentName ?? "?") (\(sample.ppid))")
                        .textSelection(.enabled)
                    if detail.parentName != nil {
                        Button("Show", action: onShowParent)
                            .buttonStyle(.borderless)
                    }
                }
            }
            row("Children", String(detail.childCount))
            row("User", userName(sample.uid))
            row("State", stateText(sample.state))
            row("Started", startedText)
            row("CPU", formatCPUPercent(sample.cpuPercent))
            row("Memory", formatMemory(sample.memoryBytes))
        }
        .font(.system(size: 12))
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            label(title)
            Text(value)
                .monospacedDigit()
                .textSelection(.enabled)
        }
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .gridColumnAlignment(.trailing)
    }

    private func textBlock(_ title: String, _ value: String?, monospaced: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value ?? "Not readable (owned by another user or the system)")
                .font(monospaced && value != nil ? .system(size: 11, design: .monospaced) : .system(size: 12))
                .foregroundStyle(value == nil ? .secondary : .primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
        }
    }

    @ViewBuilder
    private var footer: some View {
        if confirming {
            HStack(spacing: 8) {
                Text(verbatim: "Force quit \(sample.name) (\(sample.pid))?")
                    .lineLimit(1)
                Spacer()
                Button("Cancel") {
                    confirming = false
                }
                Button("Force Quit", role: .destructive) {
                    confirming = false
                    onForceQuit()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
            .font(.system(size: 12))
            .padding(12)
            .background(Color.red.opacity(0.08))
        } else {
            HStack(spacing: 8) {
                Button("Reveal in Finder") {
                    if let path = launch.executablePath {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                }
                .disabled(launch.executablePath == nil)
                Button("Copy Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(commandLine ?? "", forType: .string)
                }
                .disabled(commandLine == nil)
                Spacer()
                Button("Force Quit…") {
                    confirming = true
                }
                .disabled(!canQuit || detail.exited)
                .help(canQuit ? "Force quit" : "Owned by another user or the system")
            }
            .padding(12)
        }
    }

    /// argv joined for display and copying; arguments with spaces or quotes are single-quoted.
    private var commandLine: String? {
        guard let args = launch.arguments, !args.isEmpty else { return nil }
        return args.map { arg in
            guard arg.isEmpty || arg.contains(where: { " \"'$\\".contains($0) }) else { return arg }
            return "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        .joined(separator: " ")
    }

    private var startedText: String {
        guard let start = sample.startTime else { return "?" }
        let relative = RelativeDateTimeFormatter().localizedString(for: start, relativeTo: Date())
        return "\(start.formatted(date: .abbreviated, time: .shortened)) (\(relative))"
    }

    private func userName(_ uid: uid_t) -> String {
        guard let pw = getpwuid(uid) else { return String(uid) }
        return "\(String(cString: pw.pointee.pw_name)) (\(uid))"
    }

    private func stateText(_ state: ProcessState) -> String {
        switch state {
        case .running: "Running"
        case .sleeping: "Sleeping"
        case .idle: "Starting"
        case .stopped: "Stopped"
        case .zombie: "Zombie"
        case .unknown: "?"
        }
    }
}
