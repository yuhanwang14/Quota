import QuotaCore
import SwiftUI

struct DetailOverviewView: View {
    let store: AppStore

    var body: some View {
        let range = store.detailOverviewRange
        let sourceFilter = store.detailOverviewSourceFilter
        let ocxState = store.snapshot.usageState(for: range)
        let codexState = store.snapshot.codexTokenHistory
        let claudeState = store.snapshot.claudeHistory
        let agyState = store.snapshot.agyTokenHistory

        UsageReportTemplateView(
            store: store,
            title: "总览",
            sourceFilter: sourceFilter,
            allowsSourceSelection: true,
            range: Binding(
                get: { store.detailOverviewRange },
                set: { store.selectDetailOverviewRange($0) }
            ),
            showAllBreakdownTabs: true,
            refreshHelp: "刷新全部历史",
            onRefresh: {
                store.refreshAllHistorySources()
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
        } belowTemplate: { _ in
            DetailOverviewDataSourcesSection(store: store)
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
                message: ocxState.value != nil
                    ? "ocx 读取失败（\(err.shortDescription(locale: store.locale))），当前显示缓存"
                    : "ocx 读取失败（\(err.shortDescription(locale: store.locale))）",
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                reduceTransparency: store.reduceTransparency,
                actionTitle: "重试"
            ) {
                store.retrySource(.ocxUsage(range, .all))
            }
        } else if sourceFilter.includesOcx, store.isSourceVisible(.ocx), ocxState.isRefreshing, ocxState.value == nil {
            DetailNoticeBanner(
                message: "正在读取 ocx \(range.displayTitle) 数据…",
                systemImage: "arrow.triangle.2.circlepath",
                tint: .accentColor,
                reduceTransparency: store.reduceTransparency
            )
        }

        if sourceFilter.includesCodex, store.isSourceVisible(.codex), let codexErr = codexState.lastError, codexErr != .fileMissing {
            let bannerMsg: String = {
                if case .binaryNotFound(let tool) = codexErr, tool == "zstd" {
                    return codexState.value != nil
                        ? "Codex 原生未找到 zstd，部分压缩文件未解压"
                        : "Codex 原生未找到 zstd，未计入总览"
                }
                return codexState.value != nil
                    ? "Codex 原生部分读取（\(codexErr.shortDescription(locale: store.locale))）"
                    : "Codex 原生读取失败（\(codexErr.shortDescription(locale: store.locale))）"
            }()
            DetailNoticeBanner(
                message: bannerMsg,
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                reduceTransparency: store.reduceTransparency,
                actionTitle: "重试"
            ) {
                store.retrySource(.codexTokenHistory)
            }
        }

        if sourceFilter.includesClaude, store.isSourceVisible(.claude), let claudeErr = claudeState.lastError, claudeErr != .fileMissing {
            DetailNoticeBanner(
                message: claudeState.value != nil
                    ? "Claude Code 读取失败（\(claudeErr.shortDescription(locale: store.locale))），当前显示缓存"
                    : "Claude Code 读取失败（\(claudeErr.shortDescription(locale: store.locale))）",
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                reduceTransparency: store.reduceTransparency,
                actionTitle: "重试"
            ) {
                store.retrySource(.claudeHistory)
            }
        }

        if sourceFilter.includesAgy, store.isSourceVisible(.agy), let agyErr = agyState.lastError, agyErr != .fileMissing {
            DetailNoticeBanner(
                message: agyState.value != nil
                    ? "agy 扫描失败（\(agyErr.shortDescription(locale: store.locale))），当前显示缓存"
                    : "agy 扫描失败（\(agyErr.shortDescription(locale: store.locale))）",
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                reduceTransparency: store.reduceTransparency,
                actionTitle: "重试"
            ) {
                store.retrySource(.agyTokenHistory)
            }
        }
    }
}
