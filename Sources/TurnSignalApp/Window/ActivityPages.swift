import SwiftUI
import TurnSignalCore

struct HistoryPage: View {
    var entries: [HistoryEntry]
    var clear: () -> Void

    @State private var tool: Tool?
    @State private var isConfirming = false

    private struct Day: Identifiable {
        var id: Date
        var entries: [HistoryEntry]
    }

    private var days: [Day] {
        let shown = entries.filter { tool == nil || $0.tool == tool }
        return Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
            .map { Day(id: $0.key, entries: $0.value) }
            .sorted { $0.id > $1.id }
    }

    var body: some View {
        let days = days
        List {
            ForEach(days) { day in
                Section {
                    ForEach(day.entries) { HistoryRow(entry: $0) }
                } header: {
                    Text(day.id, format: .dateTime.weekday(.wide).month().day())
                }
            }
        }
        .overlay {
            if days.isEmpty {
                ContentUnavailableView(
                    "Nothing yet", systemImage: "clock",
                    description: Text("Every alert shows up here, with why it was or wasn't sent."))
            }
        }
        .toolbar {
            Picker("Tool", selection: $tool) {
                Text("All tools").tag(Tool?.none)
                ForEach(Tool.allCases, id: \.self) { Text($0.displayName).tag(Tool?.some($0)) }
            }
            Button("Clear history", systemImage: "trash") { isConfirming = true }.disabled(entries.isEmpty)
        }
        .confirmationDialog("Clear the whole history?", isPresented: $isConfirming) {
            Button("Clear", role: .destructive, action: clear)
        }
    }
}

private struct HistoryRow: View {
    var entry: HistoryEntry

    var body: some View {
        HStack(spacing: 12) {
            ToolBadge(tool: entry.tool, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title)
                HStack(spacing: 4) {
                    Text(entry.date, format: .dateTime.hour().minute())
                    if let folder = entry.folder { Text("in \(folder)").lineLimit(1).truncationMode(.middle) }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer()
            StatusPill(
                text: entry.outcomeText, symbol: entry.outcomeSymbol, color: entry.outcome == .sent ? .finished : .secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct HealthPage: View {
    var model: AppModel
    var show: (Page) -> Void

    @State private var didCopy = false

    var body: some View {
        Form {
            Section {
                ForEach(model.checks) { check in HealthRow(check: check) { fix($0) } }
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Health.summary(model.checks)).font(.title3.weight(.semibold)).foregroundStyle(.primary)
                    if let date = model.lastChecked {
                        Text("Checked at \(date, format: .dateTime.hour().minute())").font(.subheadline)
                    }
                }
            } footer: {
                Text("The report holds these lines and the version numbers. It has no address, folder names or paths in it.")
            }
        }
        .formStyle(.grouped)
        .toolbar {
            Button(didCopy ? "Copied" : "Copy report", systemImage: didCopy ? "checkmark" : "doc.on.doc") {
                model.copyReport()
                didCopy = true
            }
            .labelStyle(.titleAndIcon)
            Button("Check again", systemImage: "arrow.clockwise") { model.checkHealth() }
        }
        .task(id: didCopy) {
            guard didCopy else { return }
            try? await Task.sleep(for: .seconds(2))
            didCopy = false
        }
    }

    private func fix(_ fix: HealthCheck.Fix) {
        switch fix {
        case .installHelper: model.installHelper()
        case .connect(let tool), .repair(let tool): model.connect(tool)
        case .showFile(let file): NSWorkspace.shared.activateFileViewerSelecting([file])
        case .setAddress: show(.teams)
        case .openLoginItems: LoginItem.openSystemSettings()
        }
    }
}

private struct HealthRow: View {
    var check: HealthCheck
    var fix: (HealthCheck.Fix) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: check.status.symbol).foregroundStyle(check.status.color).accessibilityLabel(spoken)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.title)
                Text(check.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let action = check.fix { Button(title(action)) { fix(action) } }
        }
    }

    private var spoken: LocalizedStringKey {
        switch check.status {
        case .good: "Working"
        case .note: "For your information"
        case .problem: "Needs fixing"
        }
    }

    private func title(_ fix: HealthCheck.Fix) -> LocalizedStringKey {
        switch fix {
        case .installHelper: "Install"
        case .connect: "Connect"
        case .repair: "Repair"
        case .showFile: "Show file"
        case .setAddress: "Set address"
        case .openLoginItems: "Open Login Items"
        }
    }
}
