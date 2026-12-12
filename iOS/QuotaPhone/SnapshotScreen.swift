import QuotaShared
import SwiftUI

struct SnapshotScreen<Content: View>: View {
    let title: String
    let store: CompanionStore
    @ViewBuilder let content: (CompanionSnapshot, Date) -> Content

    var body: some View {
        NavigationStack {
            ScrollView {
                if let snapshot = store.snapshot {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        VStack(alignment: .leading, spacing: 16) {
                            FreshnessBanner(store: store, snapshot: snapshot, now: context.date)
                            content(snapshot, context.date)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                } else {
                    EmptySnapshotView(store: store)
                        .containerRelativeFrame(.vertical)
                }
            }
            .refreshable {
                await store.refresh()
            }
            .background {
                ScreenBackground()
            }
            .navigationTitle(title)
        }
    }
}

struct ScreenBackground: View {
    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            LinearGradient(
                colors: [
                    CompanionModelFamily.gpt.color.opacity(0.16),
                    CompanionModelFamily.gemini.color.opacity(0.08),
                    .clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 420)
        }
        .ignoresSafeArea()
    }
}

extension View {
    func cardSurface() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

extension CompanionSyncStatus {
    var title: String {
        switch self {
        case .idle: "尚未同步"
        case .synced: "已同步"
        case .nothingSynced: "等待 Mac 同步"
        case .needsAppUpdate: "请更新 Quota"
        case .unreadable: "数据无法读取"
        case .noAccount: "未登录 iCloud"
        case .restricted: "iCloud 受限"
        case .offline: "网络不可用"
        case .unavailable: "iCloud 暂不可用"
        }
    }

    var isWarning: Bool {
        switch self {
        case .idle, .synced, .nothingSynced: false
        case .needsAppUpdate, .unreadable, .noAccount, .restricted, .offline, .unavailable: true
        }
    }
}

struct FreshnessBanner: View {
    let store: CompanionStore
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        let message = message
        HStack(spacing: 8) {
            if store.isSyncing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: message.symbol)
                    .foregroundStyle(message.isWarning ? Color.orange : Color.secondary)
            }
            Text(message.text)
                .foregroundStyle(message.isWarning ? Color.primary : Color.secondary)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
    }

    private var message: (symbol: String, text: String, isWarning: Bool) {
        if store.showsDemoSnapshot {
            return ("sparkles", "示例数据", false)
        }
        let freshness = snapshot.freshnessText(now: now)
        switch store.status {
        case .needsAppUpdate:
            return ("arrow.down.app", "请更新 Quota", true)
        case .unreadable, .noAccount, .restricted, .offline, .unavailable:
            return ("exclamationmark.icloud", "\(store.status.title) · \(freshness)", true)
        case .idle, .synced, .nothingSynced:
            if snapshot.isStale(now: now) {
                return ("exclamationmark.triangle.fill", freshness, true)
            }
            return ("clock", freshness, false)
        }
    }
}

struct EmptySnapshotView: View {
    let store: CompanionStore

    var body: some View {
        if store.status == .idle {
            ProgressView("正在同步")
        } else {
            let content = content
            ContentUnavailableView {
                Label(content.title, systemImage: content.symbol)
            } description: {
                Text(content.description)
            } actions: {
                Button("查看示例数据") {
                    store.setShowsDemoSnapshot(true)
                }
                .buttonStyle(.glassProminent)
            }
        }
    }

    private var content: (title: String, symbol: String, description: String) {
        switch store.status {
        case .needsAppUpdate:
            ("请更新 Quota", "arrow.down.app", "Mac 上的 Quota 版本较新，请在 App Store 更新")
        case .unreadable:
            ("数据无法读取", "exclamationmark.icloud", "下拉重试")
        case .noAccount:
            ("未登录 iCloud", "icloud.slash", "在 iPhone 设置里登录与 Mac 相同的 Apple ID")
        case .restricted:
            ("iCloud 受限", "icloud.slash", "这台 iPhone 无法使用 iCloud")
        case .offline, .unavailable:
            ("无法连接 iCloud", "exclamationmark.icloud", "下拉重试")
        case .idle, .synced, .nothingSynced:
            ("还没有同步数据", "macbook.and.iphone", "在 Mac 上打开 Quota，设置里打开 同步到 iPhone")
        }
    }
}
