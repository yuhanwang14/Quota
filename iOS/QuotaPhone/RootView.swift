import QuotaShared
import SwiftUI

enum AppTab: String {
    case quota
    case usage
    case settings
}

struct RootView: View {
    let store: CompanionStore
    @State private var usageRange: CompanionUsageRange = .sevenDays
    @State private var selectedTab = LaunchArguments.initialTab

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("额度", systemImage: "gauge.with.needle", value: AppTab.quota) {
                QuotaScreen(store: store)
            }
            Tab("用量", systemImage: "chart.bar.xaxis", value: AppTab.usage) {
                UsageScreen(store: store, range: $usageRange)
            }
            Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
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
        .environment(\.locale, Locale(identifier: "zh-Hans"))
    }

    private func navigate(to destination: GlanceDestination) {
        if destination != .quota {
            usageRange = destination == .week ? .sevenDays : .today
        }
        selectedTab = destination == .quota ? .quota : .usage
    }
}
