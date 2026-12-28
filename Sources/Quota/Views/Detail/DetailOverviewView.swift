import QuotaCore
import SwiftUI

struct DetailOverviewView: View {
    let store: AppStore
    @Environment(\.locale) private var locale

    var body: some View {
        if store.snapshot.usageSourceAccess == .ready {
            usageReport.id(store.detailOverviewSourceFilter)
        } else {
            DetailPageScaffold(title: QuotaL10n.resource("sidebar.overview")) {
                SourceAccessCard(store: store)
            }
        }
    }

    private var usageReport: some View {
        let range = store.detailOverviewRange
        let sourceFilter = store.detailOverviewSourceFilter
        let ocxState = store.snapshot.usageState(for: range)
        let codexState = store.snapshot.codexTokenHistory
        let claudeState = store.snapshot.claudeHistory
        let agyState = store.snapshot.agyTokenHistory

        return UsageReportTemplateView(
            store: store,
            title: QuotaL10n.resource("sidebar.overview"),
            sourceFilter: sourceFilter,
            allowsSourceSelection: true,
            range: Binding(
                get: { store.detailOverviewRange },
                set: { store.selectDetailOverviewRange($0) }
            ),
            showAllBreakdownTabs: true,
            refreshHelp: QuotaL10n.string("detail.overview.refresh_help", table: "Detail", locale: locale),
            onRefresh: {
                if sourceFilter == .splash {
                    store.refreshLocalModel()
                } else {
                    store.refreshAllHistorySources()
                }
            }
        ) {
            sourceNoticeBanners(
                range: range,
                sourceFilter: sourceFilter,
                ocxState: ocxState,
                codexState: codexState,
                claudeState: claudeState,
                agyState: agyState
            )
        } belowTemplate: { report in
            if sourceFilter == .all, let report {
                DetailOverviewDataSourcesSection(store: store, report: report)
            }
        }
    }

    @ViewBuilder
    private func sourceNoticeBanners(
        range: UsageRange,
        sourceFilter: OverviewSourceFilter,
        ocxState: SourceFetchState<UsageReport>,
        codexState: SourceFetchState<CodexRolloutHistorySummary>,
        claudeState: SourceFetchState<ClaudeArchiveSummary>,
        agyState: SourceFetchState<AgyTokenHistorySummary>
    ) -> some View {
        if sourceFilter.includesOcx, store.isSourceVisible(.ocx), let err = ocxState.lastError {
            DetailNoticeBanner(
                message: QuotaL10n.format(
                    ocxState.value != nil ? "detail.overview.notice.ocx_read_failed_cached" : "detail.overview.notice.ocx_read_failed",
                    table: "Detail",
                    locale: locale,
                    err.displayShortDescription(locale: locale)
                ),
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                reduceTransparency: store.reduceTransparency,
                actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
            ) {
                store.retrySource(.ocxUsage(range, .all))
            }
        } else if sourceFilter.includesOcx, store.isSourceVisible(.ocx), ocxState.isRefreshing, ocxState.value == nil {
            DetailNoticeBanner(
                message: QuotaL10n.format("detail.overview.notice.loading_ocx_range", table: "Detail", locale: locale, range.displayTitle(locale: locale)),
                systemImage: "arrow.triangle.2.circlepath",
                tint: .accentColor,
                reduceTransparency: store.reduceTransparency
            )
        }

        if store.isSourceVisible(.codex), let codexErr = codexState.lastError,
           store.snapshot.codexErrorAffects(range, filter: sourceFilter, timeZone: store.currentTimeZone()) {
            let bannerMsg: String = {
                if case .binaryNotFound(let tool) = codexErr, tool == "zstd" {
                    return QuotaL10n.string(
                        codexState.value != nil ? "detail.overview.notice.codex_zstd_partial" : "detail.overview.notice.codex_zstd_excluded",
                        table: "Detail",
                        locale: locale
                    )
                }
                return QuotaL10n.format(
                    codexState.value != nil ? "detail.overview.notice.codex_partial" : "detail.overview.notice.codex_failed",
                    table: "Detail",
                    locale: locale,
                    codexErr.displayShortDescription(locale: locale)
                )
            }()
            DetailNoticeBanner(
                message: bannerMsg,
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                reduceTransparency: store.reduceTransparency,
                actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
            ) {
                store.retrySource(.codexTokenHistory)
            }
        }

        if sourceFilter.includesClaude, store.isSourceVisible(.claude), let claudeErr = claudeState.lastError, claudeErr != .fileMissing {
            DetailNoticeBanner(
                message: QuotaL10n.format(
                    claudeState.value != nil ? "detail.overview.notice.claude_failed_cached" : "detail.overview.notice.claude_failed",
                    table: "Detail",
                    locale: locale,
                    claudeErr.displayShortDescription(locale: locale)
                ),
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                reduceTransparency: store.reduceTransparency,
                actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
            ) {
                store.retrySource(.claudeHistory)
            }
        }

        if sourceFilter.includesAgy, store.isSourceVisible(.agy), let agyErr = agyState.lastError, agyErr != .fileMissing {
            DetailNoticeBanner(
                message: QuotaL10n.format(
                    agyState.value != nil ? "detail.overview.notice.agy_failed_cached" : "detail.overview.notice.agy_failed",
                    table: "Detail",
                    locale: locale,
                    agyErr.displayShortDescription(locale: locale)
                ),
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                reduceTransparency: store.reduceTransparency,
                actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
            ) {
                store.retrySource(.agyTokenHistory)
            }
        }
    }
}
