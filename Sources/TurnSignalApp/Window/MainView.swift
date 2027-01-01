import SwiftUI
import TurnSignalCore

struct MainView: View {
    @Bindable var model: AppModel
    @Bindable var navigation: Navigation
    var runSetup: () -> Void

    var body: some View {
        NavigationSplitView {
            List(selection: $navigation.page) {
                Section("Settings") {
                    ForEach(Page.settings) { page in Label(page.title, systemImage: page.symbol).tag(page) }
                }
                Section("Activity") {
                    ForEach(Page.activity) { page in
                        Label(page.title, systemImage: page.symbol)
                            .badge(page == .health ? problems : 0)
                            .tag(page)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            Group {
                switch navigation.page ?? .general {
                case .general: GeneralPage(model: model, runSetup: runSetup)
                case .tools: ToolsPage(model: model)
                case .alerts: AlertsPage(settings: $model.settings)
                case .privacy: PrivacyPage(detail: $model.settings.detail)
                case .sounds: SoundsPage(model: model)
                case .teams: TeamsPage(model: model)
                case .history: HistoryPage(entries: model.history, clear: { model.clearHistory() })
                case .health: HealthPage(model: model, show: { navigation.page = $0 })
                }
            }
            .navigationTitle((navigation.page ?? .general).title)
        }
        .problemAlert($model.problem)
    }

    private var problems: Int { model.checks.count { $0.status == .problem } }
}

extension View {
    func problemAlert(_ problem: Binding<String?>) -> some View {
        alert(
            "That didn't work", isPresented: Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } }),
            presenting: problem.wrappedValue
        ) { _ in
            Button("OK") {}
        } message: {
            Text($0)
        }
    }
}

/// A control's name with a line of explanation under it.
struct Explained: View {
    var title: LocalizedStringKey
    var text: LocalizedStringKey

    init(_ title: LocalizedStringKey, _ text: LocalizedStringKey) { (self.title, self.text) = (title, text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
