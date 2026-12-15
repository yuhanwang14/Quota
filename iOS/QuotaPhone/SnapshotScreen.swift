import QuotaDesign
import QuotaShared
import SwiftUI

enum SnapshotFreshnessMetric {
    case quota
    case usage
}

struct SnapshotScreen<Content: View>: View {
    let title: LocalizedStringKey
    let store: CompanionStore
    let freshnessMetric: SnapshotFreshnessMetric
    @ViewBuilder let content: (CompanionSnapshot, Date) -> Content

    var body: some View {
        NavigationStack {
            ScrollView {
                if let snapshot = store.snapshot {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                                Spacer(minLength: 6)
                                FreshnessBanner(
                                    store: store,
                                    snapshot: snapshot,
                                    metric: freshnessMetric,
                                    now: context.date
                                )
                            }
                            .padding(.horizontal, 4)
                            .padding(.top, QuotaStyle.small)
                            content(snapshot, context.date)
                        }
                        .frame(maxWidth: 680)
                        .padding(.horizontal, QuotaStyle.inset)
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
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

struct ScreenBackground: View {
    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            LinearGradient(
                colors: [
                    Color.blue.opacity(0.105),
                    Color.indigo.opacity(0.025),
                    .clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 380)
        }
        .ignoresSafeArea()
    }
}

extension View {
    func cardSurface(vertical: CGFloat = QuotaStyle.inset) -> some View {
        padding(.horizontal, QuotaStyle.inset)
            .padding(.vertical, vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: QuotaStyle.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: QuotaStyle.cardRadius)
                    .strokeBorder(Color.primary.opacity(0.045), lineWidth: 0.5)
            }
    }
}

extension CompanionSyncStatus {
    var title: LocalizedStringResource {
        switch self {
        case .idle: "phone.sync.status.idle"
        case .synced: "phone.sync.status.synced"
        case .nothingSynced: "phone.sync.status.nothing_synced"
        case .needsAppUpdate: "phone.sync.status.needs_update"
        case .unreadable: "phone.sync.status.unreadable"
        case .noAccount: "phone.sync.status.no_account"
        case .restricted: "phone.sync.status.restricted"
        case .offline: "phone.sync.status.offline"
        case .unavailable: "phone.sync.status.unavailable"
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
    let metric: SnapshotFreshnessMetric
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        let message = message
        HStack(spacing: 8) {
            if store.isSyncing && !store.showsDemoSnapshot {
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
        .multilineTextAlignment(.trailing)
        .accessibilityElement(children: .combine)
    }

    private var message: (symbol: String, text: String, isWarning: Bool) {
        if store.showsDemoSnapshot {
            return ("sparkles", AppLocalization.string("phone.freshness.sample_data", bundle: .main, locale: locale), false)
        }
        let freshness = switch metric {
        case .quota: snapshot.quotaFreshnessText(now: now, locale: locale)
        case .usage: snapshot.usageFreshnessText(now: now, locale: locale)
        }
        let isStale = switch metric {
        case .quota: snapshot.isQuotaStale(now: now)
        case .usage: snapshot.isUsageStale(now: now)
        }
        switch store.status {
        case .needsAppUpdate:
            return ("arrow.down.app", AppLocalization.string("phone.sync.status.needs_update", bundle: .main, locale: locale), true)
        case .unreadable, .noAccount, .restricted, .offline, .unavailable:
            return ("exclamationmark.icloud", "\(AppLocalization.string(store.status.title, locale: locale)) · \(freshness)", true)
        case .idle, .synced, .nothingSynced:
            if isStale {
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
            ProgressView("phone.sync.status.syncing")
        } else {
            let content = content
            ContentUnavailableView {
                Label(content.title, systemImage: content.symbol)
            } description: {
                Text(content.description)
            } actions: {
                Button("phone.sync.action.sync_now", systemImage: "arrow.clockwise") {
                    Task { await store.refresh() }
                }
                .buttonStyle(.glassProminent)
                .disabled(store.isSyncing)
                Button("phone.empty.action.view_sample") {
                    store.setShowsDemoSnapshot(true)
                }
                .buttonStyle(.glass)
            }
        }
    }

    private var content: (title: LocalizedStringKey, symbol: String, description: LocalizedStringKey) {
        switch store.status {
        case .needsAppUpdate:
            ("phone.sync.status.needs_update", "arrow.down.app", "phone.empty.needs_update.description")
        case .unreadable:
            ("phone.sync.status.unreadable", "exclamationmark.icloud", "phone.empty.pull_to_retry")
        case .noAccount:
            ("phone.sync.status.no_account", "icloud.slash", "phone.empty.no_account.description")
        case .restricted:
            ("phone.sync.status.restricted", "icloud.slash", "phone.empty.restricted.description")
        case .offline, .unavailable:
            ("phone.empty.offline.title", "exclamationmark.icloud", "phone.empty.pull_to_retry")
        case .idle, .synced, .nothingSynced:
            ("phone.empty.nothing_synced.title", "macbook.and.iphone", "phone.empty.nothing_synced.description")
        }
    }
}
