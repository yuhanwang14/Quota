import QuotaCore
import SwiftUI

struct DetailCodexView: View {
    let store: AppStore
    @Environment(\.locale) private var locale

    var body: some View {
        let rolloutState = store.snapshot.codexTokenHistory
        let legacyState = store.snapshot.codexHistory

        let policy = CodexDetailRenderPolicy.resolve(rolloutState: rolloutState, legacyState: legacyState)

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
                    onRetry: { store.retrySource(retryKey) }
                )
            }
        }()

        UsageReportTemplateView(
            store: store,
            title: QuotaL10n.resource("sidebar.codex"),
            sourceFilter: .codex,
            range: Binding(
                get: { store.detailCodexRange },
                set: { store.detailCodexRange = $0 }
            ),
            showAllBreakdownTabs: false,
            emptyBehavior: emptyBehavior,
            refreshHelp: QuotaL10n.string("detail.codex.refresh_help", table: "Detail", locale: locale),
            onRefresh: {
                store.retrySource(.codexTokenHistory)
                store.retrySource(.codexHistory)
            }
        ) {
            if let banner = policy.rolloutBanner {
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
            if let banner = policy.legacyBanner {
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
        } belowTemplate: { report in
            threadSummaryRow(
                report: report,
                legacyState: legacyState,
                policy: policy
            )
        }
    }

    @ViewBuilder
    private func threadSummaryRow(
        report: OverviewReport?,
        legacyState: SourceFetchState<CodexLegacySummary>,
        policy: CodexDetailRenderPolicy
    ) -> some View {
        let tz = TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current
        let resolvedCutoff = report?.codexCutoffDate ?? OverviewReport.resolveCodexCutoff(
            ocxAll: store.snapshot.ocxUsageAll.value,
            fallbackWindowStart: store.snapshot.ocxUsageToday.value?.snapshotWindowStart,
            fallbackCutoff: store.snapshot.lastKnownCodexCutoff,
            timeZone: tz
        )
        let rollout = store.displayCodexRollout(cutoff: resolvedCutoff)
        let legacy = legacyState.value
        let threadCount = rollout?.threadCount ?? legacy?.threadCount
        let mainCount = rollout?.mainThreadCount ?? legacy?.mainThreadCount
        let subCount = rollout?.subagentThreadCount ?? legacy?.subagentThreadCount
        let straddlingCount = rollout?.straddlingThreadCount ?? legacy?.straddlingThreadCount
        let cutoffDate = resolvedCutoff ?? legacy?.cutoffDate

        if threadCount != nil || cutoffDate != nil || (rollout == nil && legacy != nil) {
            AllHistoryActivity {
                HStack(spacing: 12) {
                    DetailStatCard(
                        title: QuotaL10n.string("detail.codex.card.pre_cutoff_threads", table: "Detail", locale: locale),
                        value: threadCount.map { MetricFormatters.formatTokensExact(Int64($0)) } ?? "—",
                        subtitle: (mainCount != nil && subCount != nil)
                            ? QuotaL10n.format("detail.common.main_sub_counts", table: "Detail", locale: locale, Int64(mainCount!), Int64(subCount!))
                            : nil,
                        reduceTransparency: store.reduceTransparency
                    )

                    DetailStatCard(
                        title: QuotaL10n.string("detail.codex.card.straddling_threads", table: "Detail", locale: locale),
                        value: straddlingCount.map { MetricFormatters.formatTokensExact(Int64($0)) } ?? "—",
                        reduceTransparency: store.reduceTransparency
                    )

                    DetailStatCard(
                        title: QuotaL10n.string("detail.codex.card.cutoff_date", table: "Detail", locale: locale),
                        value: cutoffDate.map { DetailFormatting.formatShortFullDate($0, locale: locale) } ?? "—",
                        reduceTransparency: store.reduceTransparency
                    )

                    if rollout == nil, let legacy {
                        DetailStatCard(
                            title: QuotaL10n.string("detail.codex.card.cumulative_threads", table: "Detail", locale: locale),
                            value: MetricFormatters.formatTokens(legacy.cumulativeTokensUsed),
                            subtitle: AppLocalization.string(policy.missingRolloutSubtitle, locale: locale),
                            reduceTransparency: store.reduceTransparency,
                            tooltip: MetricFormatters.formatTokensTooltip(legacy.cumulativeTokensUsed)
                        )
                    }
                }
            }
        }
    }
}
