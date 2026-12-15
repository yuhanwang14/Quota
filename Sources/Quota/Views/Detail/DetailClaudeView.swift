import Charts
import QuotaCore
import SwiftUI

struct DetailClaudeView: View {
    let store: AppStore

    var body: some View {
        let state = store.snapshot.claudeHistory

        UsageReportTemplateView(
            store: store,
            title: "Claude Code",
            sourceFilter: .claude,
            range: Binding(
                get: { store.detailClaudeRange },
                set: { store.detailClaudeRange = $0 }
            ),
            showAllBreakdownTabs: false,
            emptyBehavior: state.value == nil
                ? .placeholder(
                    isRefreshing: state.isRefreshing,
                    error: state.lastError,
                    emptyMessage: "未检测到 Claude Code 本地档案",
                    onRetry: { store.retrySource(.claudeHistory) }
                )
                : nil,
            refreshHelp: "刷新 Claude Code 本地档案",
            onRefresh: {
                store.retrySource(.claudeHistory)
            }
        ) {
            if let err = state.lastError, state.value != nil {
                DetailNoticeBanner(
                    message: "刷新失败（\(err.shortDescription(locale: store.locale))），当前显示缓存",
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: "重试"
                ) {
                    store.retrySource(.claudeHistory)
                }
            }
        } belowTemplate: { _ in
            if let claude = state.value {
                activityCardsRow(claude: claude)
                hourCountsCard(claude: claude)
            }
        }
    }

    private func activityCardsRow(claude: ClaudeArchiveSummary) -> some View {
        let toolSum = claude.dailyActivity.reduce(0) { SaturatingMath.addInt($0, max(0, $1.toolCallCount)) }

        return HStack(spacing: 12) {
            DetailStatCard(
                title: "会话数",
                value: MetricFormatters.formatTokensExact(Int64(claude.totalSessions)),
                reduceTransparency: store.reduceTransparency
            )
            DetailStatCard(
                title: "消息数",
                value: MetricFormatters.formatTokensExact(Int64(claude.totalMessages)),
                reduceTransparency: store.reduceTransparency
            )
            DetailStatCard(
                title: "工具调用",
                value: MetricFormatters.formatTokensExact(Int64(toolSum)),
                reduceTransparency: store.reduceTransparency
            )
        }
    }

    private func hourCountsCard(claude: ClaudeArchiveSummary) -> some View {
        let hourPoints = (0...23).map { hour in
            ClaudeHourPoint(hour: hour, count: claude.hourCounts[hour] ?? 0)
        }
        let peak = hourPoints.max(by: { $0.count < $1.count })

        return DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("24 小时活跃分布")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if let peak, peak.count > 0 {
                        Text("峰值 \(String(format: "%02d:00", peak.hour)) · \(MetricFormatters.formatTokensExact(Int64(peak.count)))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                Chart(hourPoints) { pt in
                    BarMark(
                        x: .value("小时", pt.hour),
                        y: .value("会话数", pt.count)
                    )
                    .foregroundStyle(pt.hour == peak?.hour && pt.count > 0 ? Color.accentColor : Color.accentColor.opacity(0.55))
                }
                .chartXScale(domain: 0...23)
                .chartXAxis {
                    AxisMarks(values: [0, 3, 6, 9, 12, 15, 18, 21, 23]) { value in
                        AxisValueLabel {
                            if let h = value.as(Int.self) {
                                Text("\(h)h")
                                    .font(.system(size: 10))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.primary.opacity(0.08))
                        AxisValueLabel {
                            if let c = value.as(Int.self) {
                                Text("\(c)")
                                    .font(.system(size: 10))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .frame(height: 140)
            }
        }
    }
}

private struct ClaudeHourPoint: Identifiable {
    var id: Int { hour }
    let hour: Int
    let count: Int
}
