import QuotaCore
import SwiftUI

struct DetailAntigravityView: View {
    let store: AppStore

    @State private var workspaceSortOrder = [KeyPathComparator(\AntigravityWorkspaceRow.conversationCount, order: .reverse)]
    @Environment(\.locale) private var locale

    var body: some View {
        let tokenState = store.snapshot.agyTokenHistory
        let metaState = store.snapshot.agyHistory

        let policy = AntigravityDetailRenderPolicy.resolve(tokenState: tokenState, metaState: metaState)

        let emptyBehavior: UsageTemplateEmptyBehavior? = {
            switch policy.mode {
            case .content:
                return nil
            case .missingTokensLayout:
                return .missingTokensLayout
            case .placeholder(let isRefreshing, let error, let emptyMessage, let retryKey):
                return .placeholder(
                    isRefreshing: isRefreshing,
                    error: error,
                    emptyMessage: AppLocalization.string(emptyMessage, locale: locale),
                    onRetry: {
                        if metaState.value == nil && tokenState.value == nil {
                            store.retryAntigravitySources(retryMetadata: true, retryTokens: true)
                        } else {
                            store.retrySource(retryKey)
                        }
                    }
                )
            }
        }()

        UsageReportTemplateView(
            store: store,
            title: QuotaL10n.resource("sidebar.antigravity"),
            sourceFilter: .agy,
            range: Binding(
                get: { store.detailAgyRange },
                set: { store.detailAgyRange = $0 }
            ),
            showAllBreakdownTabs: false,
            emptyBehavior: emptyBehavior,
            refreshHelp: QuotaL10n.string("detail.antigravity.refresh_help", table: "Detail", locale: locale),
            onRefresh: {
                store.retryAntigravitySources(retryMetadata: true, retryTokens: true)
            }
        ) {
            if let banner = policy.tokenBanner {
                DetailNoticeBanner(
                    message: AppLocalization.string(banner.message, locale: locale),
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
                ) {
                    store.retrySource(banner.retryKey)
                }
            }
            if let banner = policy.metaBanner {
                DetailNoticeBanner(
                    message: AppLocalization.string(banner.message, locale: locale),
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
                ) {
                    store.retrySource(banner.retryKey)
                }
            }
        } belowTemplate: { _ in
            if metaState.value != nil || tokenState.value != nil {
                AllHistoryActivity {
                    summaryCardsRow(meta: metaState.value, tokens: tokenState.value)
                    if let meta = metaState.value {
                        workspaceTableCard(meta: meta)
                    } else if policy.showsWorkspaceLoadingCard {
                        workspaceProgress
                    }
                }
            } else if policy.showsWorkspaceLoadingCard {
                workspaceProgress
            }
        }
    }

    private var workspaceProgress: some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("detail.antigravity.workspaces.loading", tableName: "Detail", bundle: .module)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func summaryCardsRow(meta: AntigravityArchiveSummary?, tokens: AgyTokenHistorySummary?) -> some View {
        let convValue = meta.map { MetricFormatters.formatTokensExact(Int64($0.totalConversations)) } ?? "—"
        let convSubtitle = meta.map {
            QuotaL10n.format("detail.common.main_sub_counts", table: "Detail", locale: locale, Int64($0.topLevelConversations), Int64($0.subagentConversations))
        }
        let thinkingText = tokens.map { MetricFormatters.formatTokens($0.totals.thinkingTokens) } ?? "—"
        let scannedText = tokens.map { "\($0.scannedDatabaseCount)" } ?? "—"

        return HStack(spacing: 12) {
            DetailStatCard(
                title: QuotaL10n.string("detail.antigravity.card.conversations", table: "Detail", locale: locale),
                value: convValue,
                subtitle: convSubtitle,
                reduceTransparency: store.reduceTransparency
            )
            DetailStatCard(
                title: QuotaL10n.string("detail.antigravity.card.thinking_tokens", table: "Detail", locale: locale),
                value: thinkingText,
                reduceTransparency: store.reduceTransparency,
                tooltip: tokens.map { MetricFormatters.formatTokensTooltip($0.totals.thinkingTokens) }
            )
            DetailStatCard(
                title: QuotaL10n.string("detail.antigravity.card.scanned_dbs", table: "Detail", locale: locale),
                value: scannedText,
                reduceTransparency: store.reduceTransparency
            )
        }
    }

    private func workspaceTableCard(meta: AntigravityArchiveSummary) -> some View {
        let items = meta.workspaces.sorted(using: workspaceSortOrder)
        let countKey = items.count == 1 ? "detail.antigravity.workspaces.count.one" : "detail.antigravity.workspaces.count.other"

        return DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("detail.antigravity.workspaces.title", tableName: "Detail", bundle: .module)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text(verbatim: QuotaL10n.format(countKey, table: "Detail", locale: locale, Int64(items.count)))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                if items.isEmpty {
                    Text("detail.antigravity.workspaces.empty", tableName: "Detail", bundle: .module)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    Table(items, sortOrder: $workspaceSortOrder) {
                        TableColumn(QuotaL10n.string("detail.antigravity.table.col.workspace", table: "Detail", locale: locale), value: \.workspaceName) { row in
                            Text(verbatim: QuotaL10n.sanitizeDisplay(row.localizedWorkspaceName(locale: locale), locale: locale))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .width(min: 200, ideal: 280)

                        TableColumn(QuotaL10n.string("detail.antigravity.table.col.conversations", table: "Detail", locale: locale), value: \.conversationCount) { row in
                            Text(verbatim: MetricFormatters.formatTokensExact(Int64(row.conversationCount)))
                                .monospacedDigit()
                        }
                        .width(min: 92, ideal: 110)

                        TableColumn(QuotaL10n.string("detail.antigravity.table.col.steps", table: "Detail", locale: locale), value: \.stepCount) { row in
                            Text(verbatim: MetricFormatters.formatTokensExact(Int64(row.stepCount)))
                                .monospacedDigit()
                        }
                        .width(min: 90, ideal: 120)
                    }
                    .id("agy-workspaces-\(locale.identifier)")
                    .frame(minHeight: 200, idealHeight: 240)
                }
            }
        }
    }
}
