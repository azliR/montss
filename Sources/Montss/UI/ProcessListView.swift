import AppKit
import MontssCore
import SwiftUI

struct ProcessListView: View {
    @Bindable var model: ProcessListModel

    var body: some View {
        VStack(spacing: 0) {
            header
            searchField
            columnHeader
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: 420, height: 520)
    }

    private var header: some View {
        HStack {
            Picker("Sort", selection: $model.sort) {
                Text("CPU").tag(ProcessSort.cpu)
                Text("Memory").tag(ProcessSort.memory)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 160)
            Spacer()
            Text("\(model.totalCount) processes")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }

    private var searchField: some View {
        TextField("Search name or PID", text: $model.query)
            .textFieldStyle(.roundedBorder)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
    }

    private var columnHeader: some View {
        HStack(spacing: 8) {
            Text("Process")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("PID")
                .frame(width: 52, alignment: .trailing)
            Text("CPU")
                .frame(width: 56, alignment: .trailing)
            Text("Memory")
                .frame(width: 72, alignment: .trailing)
            Spacer()
                .frame(width: 20)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var content: some View {
        if model.rows.isEmpty && !model.query.isEmpty {
            Text("No matching processes")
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
                Text(row.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(row.pid))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
                Text(formatCPUPercent(row.cpuPercent))
                    .monospacedDigit()
                    .frame(width: 56, alignment: .trailing)
                Text(formatMemory(row.memoryBytes))
                    .monospacedDigit()
                    .frame(width: 72, alignment: .trailing)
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
        }
    }

    private var footer: some View {
        HStack {
            Text(model.statusMessage ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button("Quit Montss") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(12)
    }
}
