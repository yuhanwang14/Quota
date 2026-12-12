import QuotaShared
import SwiftUI

struct SettingsScreen: View {
    let store: CompanionStore

    var body: some View {
        NavigationStack {
            Form {
                Section("同步") {
                    LabeledContent("状态") {
                        if store.isSyncing {
                            ProgressView()
                        } else {
                            Text(store.status.title)
                                .foregroundStyle(store.status.isWarning ? Color.orange : Color.secondary)
                        }
                    }
                    LabeledContent("更新于", value: lastUpdateText)
                    Button("立即同步") {
                        Task {
                            await store.refresh()
                        }
                    }
                    .disabled(store.isSyncing)
                }
                Section {
                    Toggle(
                        "示例数据",
                        isOn: Binding(
                            get: { store.showsDemoSnapshot },
                            set: { store.setShowsDemoSnapshot($0) }
                        )
                    )
                }
                Section("使用方法") {
                    Label("在 Mac 上打开 Quota", systemImage: "macbook")
                    Label("设置里打开 同步到 iPhone", systemImage: "arrow.triangle.2.circlepath.icloud")
                    Label("两台设备登录同一个 Apple ID", systemImage: "person.crop.circle.badge.checkmark")
                }
                Section {
                    LabeledContent("版本", value: Self.versionText)
                }
            }
            .refreshable {
                await store.refresh()
            }
            .navigationTitle("设置")
        }
    }

    private var lastUpdateText: String {
        guard let generatedAt = store.cachedSnapshot?.generatedAt else {
            return "未更新"
        }
        return generatedAt.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier: "zh-Hans")))
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}
