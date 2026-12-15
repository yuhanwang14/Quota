import QuotaCore
import SwiftUI

struct DetailCodexView: View {
    let store: AppStore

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
                    emptyMessage: AppLocalization.string(emptyMessage, locale: store.locale),
                    onRetry: { store.retrySource(retryKey) }
                )
            }
        }()

        UsageReportTemplateView(
            store: store,
            title: "Codex 原生",
            sourceFilter: .codex,
            range: Binding(
                get: { store.detailCodexRange },
                set: { store.detailCodexRange = $0 }
            ),
            showAllBreakdownTabs: false,
            emptyBehavior: emptyBehavior,
            refreshHelp: "刷新 Codex 本地日志",
            onRefresh: {
                store.retrySource(.codexTokenHistory)
                store.retrySource(.codexHistory)
            }
        ) {
            if let banner = policy.rolloutBanner {
                DetailNoticeBanner(
                    message: AppLocalization.string(banner.message, locale: store.locale),
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: "重试"
                ) {
                    store.retrySource(banner.retryKey)
                }
            }
            if let banner = policy.legacyBanner {
                DetailNoticeBanner(
                    message: AppLocalization.string(banner.message, locale: store.locale),
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: "重试"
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
            HStack(spacing: 12) {
                DetailStatCard(
                    title: "切分前线程",
                    value: threadCount.map { MetricFormatters.formatTokensExact(Int64($0)) } ?? "—",
                    subtitle: (mainCount != nil && subCount != nil)
                        ? "主对话 \(mainCount!) · 子代理 \(subCount!)"
                        : nil,
                    reduceTransparency: store.reduceTransparency
                )

                DetailStatCard(
                    title: "跨界线程",
                    value: straddlingCount.map { MetricFormatters.formatTokensExact(Int64($0)) } ?? "—",
                    reduceTransparency: store.reduceTransparency
                )

                DetailStatCard(
                    title: "切分点日期",
                    value: cutoffDate.map { DateParsingHelper.localFullDateString(from: $0) } ?? "—",
                    reduceTransparency: store.reduceTransparency
                )

                if rollout == nil, let legacy {
                    DetailStatCard(
                        title: "线程累计",
                        value: MetricFormatters.formatTokens(legacy.cumulativeTokensUsed),
                        subtitle: AppLocalization.string(policy.missingRolloutSubtitle, locale: store.locale),
                        reduceTransparency: store.reduceTransparency,
                        tooltip: MetricFormatters.formatTokensTooltip(legacy.cumulativeTokensUsed)
                    )
                }
            }
        }
    }
}
