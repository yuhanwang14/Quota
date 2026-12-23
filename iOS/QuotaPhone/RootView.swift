import QuotaShared
import SwiftUI

enum AppTab: String {
    case quota
    case usage
    case settings
}

struct RootView: View {
    let store: CompanionStore
    @State private var usageRange = LaunchArguments.initialUsageRange
    @State private var usageEntry = UUID()
    @State private var selectedTab = LaunchArguments.initialTab

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("phone.tab.quota", systemImage: "gauge.with.needle", value: AppTab.quota) {
                QuotaScreen(store: store)
            }
            Tab("phone.tab.usage", systemImage: "chart.bar.xaxis", value: AppTab.usage) {
                UsageScreen(store: store, range: $usageRange)
                    .id(usageEntry)
            }
            Tab("phone.tab.settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsScreen(store: store)
            }
        }
        .onOpenURL { url in
            if let destination = GlanceDestination(url: url) {
                navigate(to: destination)
            }
        }
        .onChange(of: GlanceRouter.shared.destination, initial: true) { _, destination in
            guard let destination else { return }
            navigate(to: destination)
            GlanceRouter.shared.destination = nil
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func navigate(to destination: GlanceDestination) {
        if destination != .quota {
            usageRange = destination == .week ? .sevenDays : .today
            usageEntry = UUID()
        }
        selectedTab = destination == .quota ? .quota : .usage
    }
}
