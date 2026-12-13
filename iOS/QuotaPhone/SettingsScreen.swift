import QuotaDesign
import QuotaShared
import SwiftUI

struct SettingsScreen: View {
    let store: CompanionStore
    @State private var showingGuide = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: QuotaStyle.inset) {
                    Text("设置")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 4)
                        .padding(.top, QuotaStyle.small)
                    SyncCard(store: store)
                    VStack(spacing: 0) {
                        LiveSessionRow(store: store)
                        Divider()
                        if store.watch.state != .absent {
                            LabeledContent {
                                Text(store.watch.state.title)
                                    .foregroundStyle(store.watch.state == .failed ? Color.orange : Color.secondary)
                            } label: {
                                Label("Apple Watch", systemImage: "applewatch")
                            }
                            .padding(.vertical, 15)
                            Divider()
                        }
                        DisclosureGroup(isExpanded: $showingGuide) {
                            VStack(alignment: .leading, spacing: 14) {
                                Label("在 Mac 上打开 Quota", systemImage: "macbook")
                                Label("在设置里打开「同步到 iPhone」", systemImage: "icloud")
                                Label("两台设备使用同一 Apple 账户", systemImage: "person.crop.circle.badge.checkmark")
                                Label("在配对的手表上安装 Quota", systemImage: "applewatch")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .font(.subheadline).foregroundStyle(.secondary)
                            .padding(.vertical, 15)
                        } label: {
                            Label("连接设备", systemImage: "macbook.and.iphone")
                                .frame(minHeight: 54)
                        }
                        Divider()
                        Toggle(isOn: Binding(
                            get: { store.showsDemoSnapshot },
                            set: { store.setShowsDemoSnapshot($0) }
                        )) {
                            Label("示例数据", systemImage: "sparkles")
                        }
                        .frame(minHeight: 56)
                    }
                    .labelStyle(SettingLabelStyle())
                    .cardSurface(vertical: 2)
                    HStack(spacing: 6) {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                        Text("Quota \(Self.versionText)")
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, QuotaStyle.inset)
                .padding(.bottom, 24)
            }
            .background { ScreenBackground() }
            .refreshable { await store.refresh() }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}

private struct SettingLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: QuotaStyle.medium) {
            configuration.icon.frame(width: 26).foregroundStyle(.tint)
            configuration.title
        }
    }
}

private struct SyncCard: View {
    let store: CompanionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 10) {
                Image(systemName: "macbook")
                connector
                Image(systemName: "icloud.fill")
                    .font(.system(size: 31, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(.linearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing), in: .circle)
                    .shadow(color: .blue.opacity(0.18), radius: 12, y: 5)
                    .symbolEffect(.pulse, isActive: store.isSyncing && !reduceMotion)
                connector
                Image(systemName: "iphone")
            }
            .font(.system(size: 27))
            .foregroundStyle(.secondary)
            .frame(maxWidth: 224)
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    if store.status.isWarning && !store.isSyncing {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Text(store.isSyncing ? "正在同步" : store.status.title)
                }
                .font(.title2.bold())
                Text(lastUpdateText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            Button {
                Task { await store.refresh() }
            } label: {
                HStack {
                    if store.isSyncing { ProgressView().controlSize(.small) }
                    else { Image(systemName: "arrow.clockwise") }
                    Text("立即同步")
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(store.isSyncing)
        }
        .frame(maxWidth: .infinity)
        .cardSurface(vertical: 24)
    }

    private var connector: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { _ in
                Circle().fill(Color.blue.opacity(0.36)).frame(width: 4, height: 4)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var lastUpdateText: String {
        if let date = store.cachedSnapshot?.generatedAt {
            return "上次更新 " + date.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier: "zh-Hans")))
        }
        switch store.status {
        case .noAccount: return "在 iPhone 设置中登录与 Mac 相同的 Apple 账户"
        case .nothingSynced: return "在 Mac 的 Quota 设置中打开「同步到 iPhone」"
        case .needsAppUpdate: return "请更新 iPhone 上的 Quota"
        default: return "iCloud"
        }
    }
}
