import AppKit
import MontssCore
import SwiftUI

struct ProcessListView: View {
    @Bindable var model: ProcessListModel
    let monitor: RunawayMonitor
    let sleepMonitor: SleepMonitor
    let openSettings: () -> Void
    @State private var hoveredPID: pid_t?

    var body: some View {
        Group {
            if let detail = model.detail {
                ProcessDetailView(
                    detail: detail,
                    canQuit: model.canQuit(detail.sample),
                    onBack: { model.closeDetail() },
                    onShowParent: { model.showParent() },
                    onForceQuit: { model.forceQuit(detail.sample) }
                )
            } else {
                list
            }
        }
        .frame(width: 420, height: 520)
    }

    private var list: some View {
        VStack(spacing: 0) {
            header
            if !monitor.flagged.isEmpty || monitor.docker != .idle {
                RunawaySection(monitor: monitor, onShow: { pid in model.query = String(pid) })
                Divider()
            }
            if sleepMonitor.blockers != [] {
                SleepSection(blockers: sleepMonitor.blockers, onShow: { pid in model.query = String(pid) })
                Divider()
                    .padding(.bottom, 8)
            }
            searchField
            columnHeader
            Divider()
            content
            if model.sort == .network {
                Text("macOS only reports your own processes, not system ones.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
            Divider()
            footer
        }
    }

    /// A legacy (always visible) scroller narrows the rows but not the header above the scroll view;
    /// pad the header by the same width so the columns line up.
    private var scrollerInset: CGFloat {
        NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }

    private var header: some View {
        HStack {
            Picker("Sort", selection: $model.sort) {
                Text("CPU").tag(ProcessSort.cpu)
                Text("Memory").tag(ProcessSort.memory)
                Text("Network").tag(ProcessSort.network)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 230)
            Spacer()
            Text("\(model.totalCount) processes")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }

    private var searchField: some View {
        SearchField(placeholder: "Search name or PID", text: $model.query)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
    }

    private var columnHeader: some View {
        HStack(spacing: 8) {
            Text("Process")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("PID")
                .frame(width: 52, alignment: .trailing)
            Text(model.sort == .network ? "Download" : "CPU")
                .frame(width: model.sort == .network ? 72 : 56, alignment: .trailing)
            Text(model.sort == .network ? "Upload" : "Memory")
                .frame(width: 72, alignment: .trailing)
            Spacer()
                .frame(width: 20)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.leading, 12)
        .padding(.trailing, 12 + scrollerInset)
        .padding(.vertical, 4)
    }

    private var emptyMessage: String? {
        if model.sort == .network, case .unavailable(let reason) = model.network {
            return "Network usage per process is not available.\n\(reason)"
        }
        guard model.rows.isEmpty else { return nil }
        if !model.query.isEmpty { return "No matching processes" }
        guard model.sort == .network else { return nil }
        return model.network == .measuring ? "Measuring…" : "No network activity since you opened this list"
    }

    @ViewBuilder
    private var content: some View {
        if let message = emptyMessage {
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.rows) { row in
                        rowView(row)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: ProcessSample) -> some View {
        if model.confirmingPID == row.pid {
            HStack(spacing: 8) {
                Text(verbatim: "Force quit \(row.name) (\(row.pid))?")
                    .lineLimit(1)
                Spacer()
                Button("Cancel") {
                    model.confirmingPID = nil
                }
                Button("Force Quit", role: .destructive) {
                    model.forceQuit(row)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color.red.opacity(0.08))
        } else {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    if monitor.flagged.contains(where: { $0.pid == row.pid }) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help("Runaway: high CPU for several minutes")
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let hint = model.hints[row.pid] {
                            Text(hint)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(row.pid))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
                if model.sort == .network {
                    let speed = model.networkSpeed(of: row)
                    Text(formatSpeed(speed?.downloadBytesPerSecond))
                        .monospacedDigit()
                        .frame(width: 72, alignment: .trailing)
                    Text(formatSpeed(speed?.uploadBytesPerSecond))
                        .monospacedDigit()
                        .frame(width: 72, alignment: .trailing)
                } else {
                    Text(formatCPUPercent(row.cpuPercent))
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                    Text(formatMemory(row.memoryBytes))
                        .monospacedDigit()
                        .frame(width: 72, alignment: .trailing)
                }
                Button {
                    model.confirmingPID = row.pid
                } label: {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.borderless)
                .frame(width: 20)
                .disabled(!model.canQuit(row))
                .help(model.canQuit(row) ? "Force quit" : "Owned by another user or the system")
            }
            .font(.system(size: 12))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(hoveredPID == row.pid ? Color.primary.opacity(0.07) : Color.clear)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside {
                    hoveredPID = row.pid
                } else if hoveredPID == row.pid {
                    hoveredPID = nil
                }
            }
            .onTapGesture { model.showDetail(row) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(row.name)
            .accessibilityAction(named: "Show details") { model.showDetail(row) }
            .help("Show details")
        }
    }

    private var footer: some View {
        HStack {
            Text(model.statusMessage ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if !monitor.zombieList.isEmpty {
                let n = monitor.zombieList.count
                Text(verbatim: "\(n) zombie\(n == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(zombieHelp)
            }
            Button("Settings…") {
                openSettings()
            }
            .keyboardShortcut(",")
            Button("Quit Montss") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(12)
    }

    private var zombieHelp: String {
        monitor.zombieList
            .map { "\($0.name) (\($0.pid)), parent \($0.parentName ?? "?") (\($0.ppid))" }
            .joined(separator: "\n")
    }
}
