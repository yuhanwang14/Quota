import QuotaCore
import SwiftUI

struct DetailAntigravityView: View {
    let store: AppStore

    @State private var workspaceSortOrder = [KeyPathComparator(\AntigravityWorkspaceRow.conversationCount, order: .reverse)]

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
                    emptyMessage: AppLocalization.string(emptyMessage, locale: store.locale),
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
            title: "Antigravity",
            sourceFilter: .agy,
            range: Binding(
                get: { store.detailAgyRange },
                set: { store.detailAgyRange = $0 }
            ),
            showAllBreakdownTabs: false,
            emptyBehavior: emptyBehavior,
            refreshHelp: "刷新 Antigravity 本地记录",
            onRefresh: {
                store.retryAntigravitySources(retryMetadata: true, retryTokens: true)
            }
        ) {
            if let banner = policy.tokenBanner {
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
            if let banner = policy.metaBanner {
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
        } belowTemplate: { _ in
            if metaState.value != nil || tokenState.value != nil {
                summaryCardsRow(meta: metaState.value, tokens: tokenState.value)
            }
            if let meta = metaState.value {
                workspaceTableCard(meta: meta)
            } else if policy.showsWorkspaceLoadingCard {
                DetailCard(reduceTransparency: store.reduceTransparency) {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在读取工作区…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func summaryCardsRow(meta: AntigravityArchiveSummary?, tokens: AgyTokenHistorySummary?) -> some View {
        let convValue = meta.map { MetricFormatters.formatTokensExact(Int64($0.totalConversations)) } ?? "—"
        let convSubtitle = meta.map { "主对话 \($0.topLevelConversations) · 子代理 \($0.subagentConversations)" }
        let thinkingText = tokens.map { MetricFormatters.formatTokens($0.totals.thinkingTokens) } ?? "—"
        let scannedText = tokens.map { "\($0.scannedDatabaseCount)" } ?? "—"

        return HStack(spacing: 12) {
            DetailStatCard(
                title: "对话",
                value: convValue,
                subtitle: convSubtitle,
                reduceTransparency: store.reduceTransparency
            )
            DetailStatCard(
                title: "思考 Token",
                value: thinkingText,
                reduceTransparency: store.reduceTransparency,
                tooltip: tokens.map { MetricFormatters.formatTokensTooltip($0.totals.thinkingTokens) }
            )
            DetailStatCard(
                title: "扫描库数",
                value: scannedText,
                reduceTransparency: store.reduceTransparency
            )
        }
    }

    private func workspaceTableCard(meta: AntigravityArchiveSummary) -> some View {
        let items = meta.workspaces.sorted(using: workspaceSortOrder)

        return DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("工作区")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("\(items.count) 个")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                if items.isEmpty {
                    Text("暂无工作区记录")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    Table(items, sortOrder: $workspaceSortOrder) {
                        TableColumn("工作区", value: \.workspaceName) { row in
                            Text(row.localizedWorkspaceName(locale: store.locale))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .width(min: 200, ideal: 280)

                        TableColumn("对话数", value: \.conversationCount) { row in
                            Text(MetricFormatters.formatTokensExact(Int64(row.conversationCount)))
                                .monospacedDigit()
                        }
                        .width(min: 80, ideal: 100)

                        TableColumn("关联步数", value: \.stepCount) { row in
                            Text(MetricFormatters.formatTokensExact(Int64(row.stepCount)))
                                .monospacedDigit()
                        }
                        .width(min: 90, ideal: 120)
                    }
                    .frame(minHeight: 200, idealHeight: 240)
                }
            }
        }
    }
}
