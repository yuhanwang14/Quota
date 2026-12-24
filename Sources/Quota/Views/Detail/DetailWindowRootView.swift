import QuotaCore
import SwiftUI

struct DetailWindowRootView: View {
    let store: AppStore

    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private let sourceItems = DetailSidebarItem.allCases.filter { $0.sourceKind != nil }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: Binding(
                get: { store.selectedDetailSidebar },
                set: { newValue in
                    if let newValue {
                        store.selectedDetailSidebar = newValue
                    }
                }
            )) {
                NavigationLink(value: DetailSidebarItem.overview) {
                    Label {
                        Text(DetailSidebarItem.overview.localizedTitle)
                    } icon: {
                        Image(systemName: DetailSidebarItem.overview.systemImage)
                    }
                }

                let visibleSources = sourceItems.filter { store.isSidebarItemVisible($0) }
                if !visibleSources.isEmpty {
                    Section {
                        ForEach(visibleSources) { item in
                            NavigationLink(value: item) {
                                Label {
                                    Text(item.localizedTitle)
                                } icon: {
                                    if let logo = item.logo {
                                        SourceLogoView(logo: logo)
                                    } else {
                                        Image(systemName: item.systemImage)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("detail.sidebar.section.data_sources", tableName: "Detail", bundle: .module)
                    }
                }

                Section {
                    NavigationLink(value: DetailSidebarItem.diagnostics) {
                        Label {
                            Text(DetailSidebarItem.diagnostics.localizedTitle)
                        } icon: {
                            Image(systemName: DetailSidebarItem.diagnostics.systemImage)
                        }
                    }
                    NavigationLink(value: DetailSidebarItem.settings) {
                        Label {
                            Text(DetailSidebarItem.settings.localizedTitle)
                        } icon: {
                            Image(systemName: DetailSidebarItem.settings.systemImage)
                        }
                    }
                } header: {
                    Text("detail.sidebar.section.system", tableName: "Detail", bundle: .module)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 200, max: 204)
        } detail: {
            detailContent
                .id(store.selectedDetailSidebar)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, idealWidth: 940, minHeight: 500, idealHeight: 620)
        .environment(\.locale, store.locale)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch store.selectedDetailSidebar {
        case .overview:
            DetailOverviewView(store: store)
                .id(store.overviewRevision)
        case .ocx:
            DetailOcxView(store: store)
        case .codex:
            DetailCodexView(store: store)
        case .claude:
            DetailClaudeView(store: store)
        case .antigravity:
            DetailAntigravityView(store: store)
        case .cursor:
            DetailCursorView(store: store)
        case .claudeDesktop, .splash, .openCode, .pi, .vscode, .ccSwitch:
            if let filter = store.selectedDetailSidebar.filter {
                UsageReportTemplateView(
                    store: store, title: filter.localizedTitle, sourceFilter: filter,
                    range: Binding(get: { store.detailClientRange }, set: { store.detailClientRange = $0 }),
                    onRefresh: {
                        if filter == .splash { store.refreshLocalModel() }
                        else { store.refreshClientHistory() }
                    }
                ) { } belowTemplate: { _ in
                    EmptyView()
                }
                .id(filter)
            }
        case .diagnostics:
            DetailDiagnosticsView(store: store)
        case .settings:
            SettingsView(store: store)
        }
    }
}
