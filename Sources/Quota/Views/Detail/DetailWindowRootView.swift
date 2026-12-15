import QuotaCore
import SwiftUI

struct DetailWindowRootView: View {
    let store: AppStore

    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private let sourceItems: [DetailSidebarItem] = [
        .ocx,
        .codex,
        .claude,
        .antigravity,
        .cursor
    ]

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
                    Label(DetailSidebarItem.overview.title, systemImage: DetailSidebarItem.overview.systemImage)
                }

                let visibleSources = sourceItems.filter { store.isSidebarItemVisible($0) }
                if !visibleSources.isEmpty {
                    Section("数据来源") {
                        ForEach(visibleSources) { item in
                            NavigationLink(value: item) {
                                Label {
                                    Text(item.title)
                                } icon: {
                                    if let logo = item.logo {
                                        SourceLogoView(logo: logo)
                                    } else {
                                        Image(systemName: item.systemImage)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("系统") {
                    NavigationLink(value: DetailSidebarItem.diagnostics) {
                        Label(DetailSidebarItem.diagnostics.title, systemImage: DetailSidebarItem.diagnostics.systemImage)
                    }
                    NavigationLink(value: DetailSidebarItem.settings) {
                        Label(DetailSidebarItem.settings.title, systemImage: DetailSidebarItem.settings.systemImage)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 190, max: 190)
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
        case .diagnostics:
            DetailDiagnosticsView(store: store)
        case .settings:
            SettingsView(store: store)
        }
    }
}
