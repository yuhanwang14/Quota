import Charts
import QuotaCore
import SwiftUI

struct DetailClaudeView: View {
    let store: AppStore
    @Environment(\.locale) private var locale

    var body: some View {
        let state = store.snapshot.claudeHistory

        UsageReportTemplateView(
            store: store,
            title: QuotaL10n.resource("sidebar.claude"),
            sourceFilter: .claude,
            range: Binding(
                get: { store.detailClaudeRange },
                set: { store.detailClaudeRange = $0 }
            ),
            showAllBreakdownTabs: false,
            emptyBehavior: state.value == nil && store.snapshot.clientHistory?.hasUsage(.claude) != true
                ? .placeholder(
                    isRefreshing: state.isRefreshing,
                    error: state.lastError,
                    emptyMessage: QuotaL10n.string("detail.claude.empty", table: "Detail", locale: locale),
                    onRetry: { store.retrySource(.claudeHistory) }
                )
                : nil,
            refreshHelp: QuotaL10n.string("detail.claude.refresh_help", table: "Detail", locale: locale),
            onRefresh: {
                store.retrySource(.claudeHistory)
            }
        ) {
            if let err = state.lastError, state.value != nil {
                DetailNoticeBanner(
                    message: QuotaL10n.format("detail.common.refresh_failed_cached", table: "Detail", locale: locale, err.displayShortDescription(locale: locale)),
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange,
                    reduceTransparency: store.reduceTransparency,
                    actionTitle: QuotaL10n.resource("detail.common.retry", table: "Detail")
                ) {
                    store.retrySource(.claudeHistory)
                }
            }
        } belowTemplate: { _ in
            if let claude = state.value {
                AllHistoryActivity {
                    activityCardsRow(claude: claude)
                    hourCountsCard(claude: claude)
                }
            }
        }
    }

    private func activityCardsRow(claude: ClaudeArchiveSummary) -> some View {
        let toolSum = claude.dailyActivity.reduce(0) { SaturatingMath.addInt($0, max(0, $1.toolCallCount)) }

        return HStack(spacing: 12) {
            DetailStatCard(
                title: QuotaL10n.string("detail.claude.card.sessions", table: "Detail", locale: locale),
                value: MetricFormatters.formatTokensExact(Int64(claude.totalSessions)),
                reduceTransparency: store.reduceTransparency
            )
            DetailStatCard(
                title: QuotaL10n.string("detail.claude.card.messages", table: "Detail", locale: locale),
                value: MetricFormatters.formatTokensExact(Int64(claude.totalMessages)),
                reduceTransparency: store.reduceTransparency
            )
            DetailStatCard(
                title: QuotaL10n.string("detail.claude.card.tool_calls", table: "Detail", locale: locale),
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
        let hourLabel = QuotaL10n.string("detail.claude.chart.hour", table: "Detail", locale: locale)
        let sessionsLabel = QuotaL10n.string("detail.claude.card.sessions", table: "Detail", locale: locale)

        return DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("detail.claude.hourly.title", tableName: "Detail", bundle: .module)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if let peak, peak.count > 0 {
                        Text(verbatim: QuotaL10n.format(
                            "detail.claude.hourly.peak",
                            table: "Detail",
                            locale: locale,
                            String(format: "%02d:00", peak.hour),
                            MetricFormatters.formatTokensExact(Int64(peak.count))
                        ))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                Chart(hourPoints) { pt in
                    BarMark(
                        x: .value(hourLabel, pt.hour),
                        y: .value(sessionsLabel, pt.count)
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
