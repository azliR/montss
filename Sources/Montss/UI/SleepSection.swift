import MontssCore
import SwiftUI

/// One line naming what keeps the screen (or the Mac) awake; expands to the full list.
struct SleepSection: View {
    let blockers: [SleepBlocker]?
    let onShow: (pid_t) -> Void
    @State private var expanded = false

    private static let rowHeight: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let blockers {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        icon(keepsDisplayOn: blockers.contains(where: \.keepsDisplayOn))
                        Text(verbatim: summary(blockers))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer()
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "Hides the list" : "Shows the list")
                if expanded {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(blockers) { row($0) }
                        }
                    }
                    .frame(height: Self.rowHeight * min(CGFloat(blockers.count), 4.5))
                }
            } else {
                HStack(spacing: 6) {
                    icon(keepsDisplayOn: false)
                    Text("Keeping awake: ?")
                }
                .help("macOS did not report which apps prevent sleep")
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func icon(keepsDisplayOn: Bool) -> some View {
        Image(systemName: keepsDisplayOn ? "sun.max.fill" : "moon.zzz")
            .foregroundStyle(keepsDisplayOn ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            .frame(width: 16)
    }

    private func summary(_ blockers: [SleepBlocker]) -> String {
        let display = blockers.filter(\.keepsDisplayOn)
        let shown = display.isEmpty ? blockers : display
        let prefix = display.isEmpty ? "Mac kept awake by" : "Screen kept on by"
        let more = shown.count > 1 ? " and \(shown.count - 1) more" : ""
        return "\(prefix) \(shown[0].label)\(more)"
    }

    private func row(_ blocker: SleepBlocker) -> some View {
        HStack(spacing: 6) {
            icon(keepsDisplayOn: blocker.keepsDisplayOn)
                .help(blocker.keepsDisplayOn ? "Keeps the screen on" : "Keeps the Mac awake; the screen can turn off")
                .accessibilityLabel(blocker.keepsDisplayOn ? "Keeps the screen on" : "Keeps the Mac awake")
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: blocker.label)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: blocker.reasons.joined(separator: ", "))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .help(blocker.reasons.joined(separator: "\n"))
            Spacer()
            Text(verbatim: blocker.since.map { formatElapsed(Date().timeIntervalSince($0)) } ?? "?")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button("Show") { onShow(blocker.pid) }
                .buttonStyle(.borderless)
        }
        .frame(height: Self.rowHeight)
    }
}
