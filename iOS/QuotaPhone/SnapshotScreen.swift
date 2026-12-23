import QuotaDesign
import QuotaShared
import SwiftUI

enum SnapshotFreshnessMetric {
    case quota
    case usage
}

struct SnapshotScreen<Content: View>: View {
    @State private var showsGuide = false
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
                            SnapshotHeader(
                                title: title,
                                store: store,
                                snapshot: snapshot,
                                metric: freshnessMetric,
                                now: context.date
                            )
                            .padding(.horizontal, 4)
                            .padding(.top, QuotaStyle.small)
                            content(snapshot, context.date)
                        }
                        .frame(maxWidth: 680)
                        .padding(.horizontal, QuotaStyle.inset)
                        .padding(.bottom, 24)
                    }
                } else {
                    ZStack {
                        Color.clear.containerRelativeFrame(.vertical)
                        EmptySnapshotView(store: store) { showsGuide = true }
                    }
                }
            }
            .refreshable {
                await store.refresh()
            }
            .background {
                ScreenBackground()
            }
            .navigationDestination(isPresented: $showsGuide) { ConnectionGuide() }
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

private struct SnapshotHeader: View {
    let title: LocalizedStringKey
    let store: CompanionStore
    let snapshot: CompanionSnapshot
    let metric: SnapshotFreshnessMetric
    let now: Date
    @Environment(\.locale) private var locale
    @State private var showsTimestamp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    heading.fixedSize()
                    Spacer(minLength: 6)
                    if let date { timestamp(date).fixedSize() }
                }
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    if let date { timestamp(date) }
                }
            }
            if store.status.isWarning {
                Label {
                    if store.status == .needsAppUpdate {
                        Text("phone.empty.needs_update.description")
                    } else {
                        Text(store.status.title)
                    }
                } icon: {
                    Image(systemName: store.status == .needsAppUpdate ? "arrow.down.app" : "exclamationmark.icloud")
                        .foregroundStyle(.orange)
                }
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var heading: some View {
        Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
    }

    private var date: Date? {
        metric == .quota ? snapshot.quotaUpdatedAt : snapshot.usageUpdatedAt
    }

    private func timestamp(_ date: Date) -> some View {
        let stale = metric == .quota ? snapshot.isQuotaStale(now: now) : snapshot.isUsageStale(now: now)
        let freshness = metric == .quota
            ? snapshot.quotaFreshnessText(now: now, locale: locale)
            : snapshot.usageFreshnessText(now: now, locale: locale)
        return Button {
            showsTimestamp = true
        } label: {
            HStack(spacing: 6) {
                if store.isSyncing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
                        .foregroundStyle(stale ? Color.orange : .secondary)
                }
                Text(freshness)
                    .foregroundStyle(stale ? .primary : .secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.medium).monospacedDigit())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(freshness)
        .accessibilityValue(Text(date, format: .dateTime.year().month().day().hour().minute().locale(locale)))
        .popover(isPresented: $showsTimestamp) {
            VStack(spacing: 6) {
                Text(date, format: .dateTime.year().month().day().locale(locale))
                    .foregroundStyle(.secondary)
                Text(date, format: .dateTime.hour().minute().locale(locale))
                    .font(QuotaStyle.number(.title2))
                    .fixedSize()
            }
            .padding()
            .presentationCompactAdaptation(.popover)
        }
    }
}

struct SyncActions: View {
    let store: CompanionStore
    var fullWidth = false
    let showGuide: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if store.status == .noAccount {
            Button(action: showGuide) {
                if size.isAccessibilitySize {
                    Text("phone.settings.guide.title")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                } else {
                    Label("phone.settings.guide.title", systemImage: "macbook.and.iphone")
                        .frame(maxWidth: fullWidth ? .infinity : nil)
                }
            }
            .buttonStyle(.glassProminent)
            retry("phone.sync.action.after_sign_in")
                .buttonStyle(.borderless)
        } else if store.status == .needsAppUpdate {
            retry("phone.sync.action.check_again")
                .buttonStyle(.borderless)
        } else {
            retry("phone.sync.action.sync_now")
                .buttonStyle(.glassProminent)
        }
    }

    private func retry(_ title: LocalizedStringKey) -> some View {
        Button {
            Task { await store.refresh() }
        } label: {
            HStack {
                if store.isSyncing {
                    ProgressView().controlSize(.small)
                } else if !size.isAccessibilitySize {
                    Image(systemName: "arrow.clockwise")
                }
                Text(title)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: store.status == .noAccount || store.status == .needsAppUpdate ? 44 : 32)
            .contentShape(Rectangle())
        }
        .disabled(store.isSyncing)
    }
}

struct EmptySnapshotView: View {
    let store: CompanionStore
    let showGuide: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if store.status == .idle {
            ProgressView("phone.sync.status.syncing")
        } else if size.isAccessibilitySize {
            VStack(spacing: 16) {
                Text(content.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if let description = content.description {
                    Text(description).font(.subheadline).foregroundStyle(.secondary)
                }
                SyncActions(store: store, fullWidth: true, showGuide: showGuide)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(20)
        } else {
            let content = content
            ContentUnavailableView {
                Label(content.title, systemImage: content.symbol)
            } description: {
                if let description = content.description {
                    Text(description)
                }
            } actions: {
                VStack(spacing: 12) {
                    SyncActions(store: store, showGuide: showGuide)
                }
                .controlSize(.large)
                .multilineTextAlignment(.center)
            }
        }
    }

    private var content: (title: LocalizedStringKey, symbol: String, description: LocalizedStringKey?) {
        switch store.status {
        case .needsAppUpdate:
            ("phone.sync.status.needs_update", "arrow.down.app", "phone.empty.needs_update.description")
        case .unreadable:
            ("phone.sync.status.unreadable", "exclamationmark.icloud", nil)
        case .noAccount:
            ("phone.sync.status.no_account", "icloud.slash", "phone.empty.no_account.description")
        case .restricted:
            ("phone.sync.status.restricted", "icloud.slash", "phone.empty.restricted.description")
        case .offline, .unavailable:
            ("phone.empty.offline.title", "exclamationmark.icloud", nil)
        case .idle, .synced, .nothingSynced:
            ("phone.empty.nothing_synced.title", "macbook.and.iphone", "phone.empty.nothing_synced.description")
        }
    }
}
