import SwiftUI

enum AppTab: String {
    case quota
    case usage
    case settings
}

struct RootView: View {
    let store: CompanionStore
    @State private var selectedTab = LaunchArguments.initialTab

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("额度", systemImage: "gauge.with.needle", value: AppTab.quota) {
                QuotaScreen(store: store)
            }
            Tab("用量", systemImage: "chart.bar.xaxis", value: AppTab.usage) {
                UsageScreen(store: store)
            }
            Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
                SettingsScreen(store: store)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(\.locale, Locale(identifier: "zh-Hans"))
    }
}
