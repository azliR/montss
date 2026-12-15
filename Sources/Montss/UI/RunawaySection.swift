import Foundation
import MontssCore
import SwiftUI

struct RunawaySection: View {
    let monitor: RunawayMonitor
    let onShow: (pid_t) -> Void
    @State private var confirmingStopID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Runaway processes")
                    .font(.system(size: 12, weight: .semibold))
            }
            ForEach(monitor.flagged) { f in
                HStack(spacing: 8) {
                    Text(f.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(f.kind == .orphanedRunaway ? "orphaned" : "runaway")
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            f.kind == .orphanedRunaway
                                ? Color.red.opacity(0.2) : Color.orange.opacity(0.2),
                            in: Capsule()
                        )
                    Spacer()
                    Text(formatCPUPercent(f.cpuPercent))
                        .monospacedDigit()
                    Text(verbatim: "for \(max(1, Int(Date().timeIntervalSince(f.overSince) / 60))) min")
                        .foregroundStyle(.secondary)
                    Button("Show") {
                        onShow(f.pid)
                    }
                    .buttonStyle(.borderless)
                }
                .font(.system(size: 12))
            }
            if showsDocker {
                dockerBlock
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.10))
    }

    private var showsDocker: Bool {
        monitor.flagged.contains(where: { $0.vmHost != nil }) || monitor.docker != .idle
    }

    @ViewBuilder
    private var dockerBlock: some View {
        switch monitor.docker {
        case .idle:
            EmptyView()
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking Docker containers…")
            }
            .font(.system(size: 12))
        case .loaded(let culprit?, _):
            if confirmingStopID == culprit.id {
                HStack(spacing: 8) {
                    Text(verbatim: "Stop container \(culprit.name)?")
                        .lineLimit(1)
                    Spacer()
                    Button("Cancel") {
                        confirmingStopID = nil
                    }
                    Button("Stop", role: .destructive) {
                        confirmingStopID = nil
                        monitor.stopContainer(culprit)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
                .font(.system(size: 12))
                .padding(.vertical, 4)
                .background(Color.red.opacity(0.08))
            } else {
                HStack(spacing: 8) {
                    Text(verbatim: "Busiest container: \(culprit.name)")
                    Text(formatCPUPercent(culprit.cpuPercent))
                        .monospacedDigit()
                    Spacer()
                    Button("Stop container") {
                        confirmingStopID = culprit.id
                    }
                }
                .font(.system(size: 12))
            }
        case .loaded(nil, _):
            Text("No running containers")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .failed(let message):
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let message = monitor.dockerMessage {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
