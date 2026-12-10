import AppKit
import Charts
import QuotaCore
import SwiftUI

private enum OverviewActivityMode: String, CaseIterable, Identifiable {
    case bar
    case calendar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bar: return "柱状"
        case .calendar: return "日历"
        }
    }
}

private enum OverviewBreakdownTab: String, CaseIterable, Identifiable {
    case models
    case providers
    case accounts
    case apps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .models: return "模型"
        case .providers: return "提供方"
        case .accounts: return "账号池"
        case .apps: return "应用"
        }
    }
}

enum UsageTemplateEmptyBehavior {
    case placeholder(isRefreshing: Bool, error: SourceError?, emptyMessage: String, onRetry: () -> Void)
    case missingTokensLayout
}

struct UsageReportTemplateView<NoticeBanners: View, BelowContent: View>: View {
    let store: AppStore
    let title: String
    let sourceFilter: OverviewSourceFilter
    let allowsSourceSelection: Bool
    @Binding var range: UsageRange
    var ocxSurface: Binding<UsageSurface>? = nil
    let showAllBreakdownTabs: Bool
    let isNoTokenSource: Bool
    let emptyBehavior: UsageTemplateEmptyBehavior?
    let refreshHelp: String
    let onRefresh: () -> Void
    @ViewBuilder let noticeBanners: NoticeBanners
    @ViewBuilder let belowTemplate: (OverviewReport?) -> BelowContent

    private let selectableRanges: [UsageRange] = [.all, .thirtyDays, .sevenDays]

    @State private var activityMode: OverviewActivityMode = .calendar
    @State private var breakdownTab: OverviewBreakdownTab = .models
    @State private var searchText: String = ""

    init(
        store: AppStore,
        title: String,
        sourceFilter: OverviewSourceFilter,
        allowsSourceSelection: Bool = false,
        range: Binding<UsageRange>,
        ocxSurface: Binding<UsageSurface>? = nil,
        showAllBreakdownTabs: Bool = false,
        isNoTokenSource: Bool = false,
        emptyBehavior: UsageTemplateEmptyBehavior? = nil,
        refreshHelp: String = "刷新数据",
        onRefresh: @escaping () -> Void,
        @ViewBuilder noticeBanners: () -> NoticeBanners = { EmptyView() },
        @ViewBuilder belowTemplate: @escaping (OverviewReport?) -> BelowContent
    ) {
        self.store = store
        self.title = title
        self.sourceFilter = sourceFilter
        self.allowsSourceSelection = allowsSourceSelection
        self._range = range
        self.ocxSurface = ocxSurface
        self.showAllBreakdownTabs = showAllBreakdownTabs
        self.isNoTokenSource = isNoTokenSource
        self.emptyBehavior = emptyBehavior
        self.refreshHelp = refreshHelp
        self.onRefresh = onRefresh
        self.noticeBanners = noticeBanners()
        self.belowTemplate = belowTemplate
    }

    var body: some View {
        let currentSurface = ocxSurface?.wrappedValue ?? .all
        let targetKey = store.overviewCacheKey(
            range: range,
            sourceFilter: sourceFilter,
            ocxSurface: currentSurface
        )
        let bundle = (!isNoTokenSource && emptyBehavior == nil)
            ? store.detailReportBundle(for: targetKey)
            : nil

        DetailPageScaffold(title: title) {
            HStack(spacing: 8) {
                Picker("范围", selection: $range) {
                    ForEach(selectableRanges, id: \.self) { item in
                        Text(item.displayTitle).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 162)

                if allowsSourceSelection {
                    Picker("来源", selection: Binding(
                        get: { store.detailOverviewSourceFilter },
                        set: { store.detailOverviewSourceFilter = $0 }
                    )) {
                        ForEach(store.visibleOverviewSourceFilters()) { item in
                            Text(item.displayTitle).tag(item)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 118)
                }

                if let ocxSurface {
                    Picker("入口", selection: ocxSurface) {
                        Text("全部").tag(UsageSurface.all)
                        Text("Codex").tag(UsageSurface.codex)
                        Text("Claude").tag(UsageSurface.claude)
                        Text("Grok").tag(UsageSurface.grok)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 204)
                }

                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                }
                .controlSize(.small)
                .hoverCard(refreshHelp)
                .accessibilityLabel("刷新")
            }
        } content: {
            noticeBanners

            if isNoTokenSource {
                emptyMetricCardsRow
                collapsedNoTokenCard
                belowTemplate(nil)
            } else if let emptyBehavior {
                switch emptyBehavior {
                case .missingTokensLayout:
                    emptyMetricCardsRow
                    collapsedNoTokenCard
                    belowTemplate(nil)
                case .placeholder(let isRefreshing, let error, let emptyMessage, let onRetry):
                    DetailSourcePlaceholder(
                        isRefreshing: isRefreshing,
                        error: error,
                        emptyMessage: emptyMessage,
                        reduceTransparency: store.reduceTransparency,
                        onRetry: onRetry
                    )
                    belowTemplate(nil)
                }
            } else if let bundle {
                let report = bundle.report
                let chartData = bundle.chartData

                metricCardsRow(report: report, chartData: chartData)
                statsStrip(report: report)
                OverviewDailyActivityCard(
                    chartData: chartData,
                    rangeTotalTokens: report.summary.totalTokens,
                    range: report.range,
                    sourceFilter: report.sourceFilter,
                    timeZone: store.currentTimeZone(),
                    reduceTransparency: store.reduceTransparency,
                    activityMode: $activityMode
                )
                OverviewBreakdownSection(
                    report: report,
                    showAllTabs: showAllBreakdownTabs,
                    hideEmptyColumns: !allowsSourceSelection,
                    reduceTransparency: store.reduceTransparency,
                    breakdownTab: $breakdownTab,
                    searchText: $searchText
                )
                belowTemplate(report)
            } else {
                DetailCard(reduceTransparency: store.reduceTransparency) {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在计算…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
                }
                belowTemplate(nil)
            }
        }
        .onAppear {
            if !isNoTokenSource && emptyBehavior == nil {
                store.ensureDetailReportCurrent(
                    range: range,
                    sourceFilter: sourceFilter,
                    ocxSurface: currentSurface
                )
            }
        }
        .onChange(of: targetKey) { _, _ in
            if !isNoTokenSource && emptyBehavior == nil {
                store.ensureDetailReportCurrent(
                    range: range,
                    sourceFilter: sourceFilter,
                    ocxSurface: currentSurface
                )
            }
        }
    }

    private var emptyMetricCardsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(0..<4, id: \.self) { idx in
                    emptyMetricCard(at: idx)
                        .frame(minWidth: 160, maxWidth: .infinity)
                }
            }

            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    emptyMetricCard(at: 0)
                    emptyMetricCard(at: 1)
                }
                HStack(alignment: .top, spacing: 8) {
                    emptyMetricCard(at: 2)
                    emptyMetricCard(at: 3)
                }
            }
        }
    }

    @ViewBuilder
    private func emptyMetricCard(at index: Int) -> some View {
        switch index {
        case 0:
            metricCardWithSparkline(title: "请求数", value: "—", subtitle: "—", points: [], tooltip: "")
        case 1:
            metricCardWithSparkline(title: "Token 总数", value: "—", subtitle: "—", points: [], tooltip: "")
        case 2:
            metricCardWithSparkline(title: "API 估算", value: "—", subtitle: "—", points: [], tooltip: "")
        default:
            cacheHitMetricCard(valueText: "—", ratio: 0, cacheReadTokens: nil, tooltip: "")
        }
    }

    private var collapsedNoTokenCard: some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            HStack {
                Text("无逐日 Token 记录")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(minHeight: 40, alignment: .leading)
        }
    }

    private func metricCardsRow(report: OverviewReport, chartData: OverviewChartData) -> some View {
        let minCardWidth = Self.fourColumnMinCardWidth(report: report, chartData: chartData)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(0..<4, id: \.self) { idx in
                    metricCard(at: idx, report: report, chartData: chartData)
                        .frame(minWidth: minCardWidth, idealWidth: minCardWidth, maxWidth: .infinity)
                }
            }

            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    metricCard(at: 0, report: report, chartData: chartData)
                    metricCard(at: 1, report: report, chartData: chartData)
                }
                HStack(alignment: .top, spacing: 8) {
                    metricCard(at: 2, report: report, chartData: chartData)
                    metricCard(at: 3, report: report, chartData: chartData)
                }
            }
        }
    }

    private static func fourColumnMinCardWidth(report: OverviewReport, chartData: OverviewChartData) -> CGFloat {
        let s = report.summary
        let isClaudeOnly = (report.sourceFilter == .claude)
        let reqValue = isClaudeOnly ? "—" : MetricFormatters.formatTokensExact(Int64(s.requests))
        let reqSub = "\(s.activeDays) 天有活动"
        let tokValue = MetricFormatters.formatTokens(s.totalTokens)
        let tokSub = "输入 \(MetricFormatters.formatTokens(s.inputTokens)) · 输出 \(MetricFormatters.formatTokens(s.outputTokens))"
        let costValue = CostDisplayHelper.panelSummaryCostText(s)
        let costSub = dailyAverageCostSubtitle(summary: s)
        let cacheHitRate = s.cacheHitRate
        let cacheValue = MetricFormatters.formatPercent(cacheHitRate)
        let cacheSub = "缓存读 \(MetricFormatters.formatTokens(s.cacheReadTokens))"

        let valueFont: NSFont = {
            let base = NSFont.monospacedDigitSystemFont(ofSize: 20, weight: .semibold)
            if let desc = base.fontDescriptor.withDesign(.rounded), let rounded = NSFont(descriptor: desc, size: 20) {
                return rounded
            }
            return base
        }()
        let subFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        let cardHorizontalPadding: CGFloat = 28
        let sparklineSlot: CGFloat = 48

        func width(_ text: String, font: NSFont) -> CGFloat {
            ceil((text as NSString).size(withAttributes: [.font: font]).width)
        }

        let card0 = max(
            width(reqValue, font: valueFont) * 0.75 + (!isClaudeOnly && chartData.requestSparkline.count >= 2 ? sparklineSlot : 0),
            width(reqSub, font: subFont) * 0.75
        ) + cardHorizontalPadding
        let card1 = max(
            width(tokValue, font: valueFont) * 0.75 + (chartData.tokenSparkline.count >= 2 ? sparklineSlot : 0),
            width(tokSub, font: subFont) * 0.75
        ) + cardHorizontalPadding
        let card2 = max(
            width(costValue, font: valueFont) * 0.75 + (chartData.costSparkline.count >= 2 ? sparklineSlot : 0),
            width(costSub, font: subFont) * 0.75
        ) + cardHorizontalPadding
        let card3 = max(
            width(cacheValue, font: valueFont) * 0.75,
            width(cacheSub, font: subFont) * 0.75
        ) + cardHorizontalPadding

        return max(172, ceil(max(max(card0, card1), max(card2, card3))))
    }

    @ViewBuilder
    private func metricCard(
        at index: Int,
        report: OverviewReport,
        chartData: OverviewChartData
    ) -> some View {
        let s = report.summary
        switch index {
        case 0:
            if report.sourceFilter == .claude {
                metricCardWithSparkline(
                    title: "请求数",
                    value: "—",
                    subtitle: "\(s.activeDays) 天有活动",
                    points: [],
                    tooltip: "无 API 请求计数\n活跃天数：\(s.activeDays) 天"
                )
            } else {
                let reqTooltip = [
                    "总请求：\(MetricFormatters.formatTokensExact(Int64(s.requests)))",
                    "已计量：\(MetricFormatters.formatTokensExact(Int64(s.measuredRequests)))",
                    "活跃天数：\(s.activeDays) 天"
                ].joined(separator: "\n")
                metricCardWithSparkline(
                    title: "请求数",
                    value: MetricFormatters.formatTokensExact(Int64(s.requests)),
                    subtitle: "\(s.activeDays) 天有活动",
                    points: chartData.requestSparkline,
                    tooltip: reqTooltip
                )
            }
        case 1:
            let tokTooltip = [
                "总计：\(MetricFormatters.formatTokensTooltip(s.totalTokens))",
                "输入：\(MetricFormatters.formatTokensTooltip(s.inputTokens))",
                "输出：\(MetricFormatters.formatTokensTooltip(s.outputTokens))",
                "缓存命中：\(MetricFormatters.formatTokensTooltip(s.cacheReadTokens))",
                "缓存写入：\(MetricFormatters.formatTokensTooltip(s.cacheWriteTokens))"
            ].joined(separator: "\n")
            metricCardWithSparkline(
                title: "Token 总数",
                value: MetricFormatters.formatTokens(s.totalTokens),
                subtitle: "输入 \(MetricFormatters.formatTokens(s.inputTokens)) · 输出 \(MetricFormatters.formatTokens(s.outputTokens))",
                points: chartData.tokenSparkline,
                tooltip: tokTooltip
            )
        case 2:
            let costValueText = CostDisplayHelper.panelSummaryCostText(s)
            let costSubtitle = Self.dailyAverageCostSubtitle(summary: s)
            let costTooltip = overviewCostTooltip(summary: s, sourceFilter: report.sourceFilter)
            metricCardWithSparkline(
                title: "API 估算",
                value: costValueText,
                subtitle: costSubtitle,
                points: chartData.costSparkline,
                tooltip: costTooltip
            )
        default:
            let rate = s.cacheHitRate
            let rateText = MetricFormatters.formatPercent(rate)
            let cacheTooltip = Self.cacheTooltipText(for: s, rateText: rateText)
            cacheHitMetricCard(
                valueText: rateText,
                ratio: rate.map { min(max($0, 0), 1) } ?? 0,
                cacheReadTokens: s.cacheReadTokens,
                tooltip: cacheTooltip
            )
        }
    }

    private static func cacheTooltipText(for summary: OverviewSummary, rateText: String) -> String {
        var lines = [
            "缓存命中：\(rateText)",
            "缓存读取：\(MetricFormatters.formatTokensTooltip(summary.cacheReadTokens))"
        ]
        if let observedInput = summary.cacheObservedInputTokens, observedInput > 0 {
            lines.append("已观测输入：\(MetricFormatters.formatTokensTooltip(observedInput))")
        }
        lines.append("输入总计：\(MetricFormatters.formatTokensTooltip(summary.inputTokens))")
        lines.append("缓存写入：\(MetricFormatters.formatTokensTooltip(summary.cacheWriteTokens))")
        return lines.joined(separator: "\n")
    }

    private static func dailyAverageCostSubtitle(summary: OverviewSummary) -> String {
        guard let cost = summary.estimatedCostUsd, cost.isFinite, summary.activeDays > 0 else {
            return "日均 —"
        }
        let avg = cost / Double(summary.activeDays)
        let formatted = MetricFormatters.formatCostUsd(avg)
        return CostDisplayHelper.isPureActualOverviewSpend(summary)
            ? "日均 \(formatted)"
            : "日均 ~\(formatted)"
    }

    private static func formatOptionalRequestCount(_ count: Int?) -> String {
        guard let count else { return "—" }
        return MetricFormatters.formatTokensExact(Int64(count))
    }

    private static func buildCoverageTooltip(valueText: String, breakdown cb: OverviewCoverageBreakdown, includesOcx: Bool) -> String {
        var lines = ["覆盖率：\(valueText)"]
        if includesOcx {
            lines.append("提供方上报：\(formatOptionalRequestCount(cb.reportedRequestsOrNil))")
            lines.append("估算：\(formatOptionalRequestCount(cb.estimatedRequestsOrNil))")
            lines.append("未上报：\(formatOptionalRequestCount(cb.unreportedRequestsOrNil))")
            lines.append("不支持：\(formatOptionalRequestCount(cb.unsupportedRequestsOrNil))")
        }
        if cb.codexMeasuredRequests > 0 {
            lines.append("Codex 原生：\(MetricFormatters.formatTokensExact(Int64(cb.codexMeasuredRequests)))")
        }
        if cb.agyMeasuredSteps > 0 {
            lines.append("agy 计量：\(MetricFormatters.formatTokensExact(Int64(cb.agyMeasuredSteps)))")
        }
        if cb.unclassifiedRequests > 0 {
            lines.append("未分类：\(MetricFormatters.formatTokensExact(Int64(cb.unclassifiedRequests)))")
        }
        return lines.joined(separator: "\n")
    }

    private func metricCardWithSparkline(
        title: String,
        value: String,
        subtitle: String,
        points: [OverviewSparklinePoint],
        tooltip: String
    ) -> some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(alignment: .bottom, spacing: 4) {
                    Text(value)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)

                    Spacer(minLength: 0)

                    if points.count >= 2 {
                        SparklineShape(points: points)
                            .stroke(
                                Color.accentColor.opacity(0.85),
                                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                            )
                            .frame(width: 44, height: 26)
                    } else {
                        Color.clear
                            .frame(width: 44, height: 26)
                    }
                }

                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        }
        .hoverCard(tooltip)
    }

    private func cacheHitMetricCard(
        valueText: String,
        ratio: Double,
        cacheReadTokens: Int64?,
        tooltip: String
    ) -> some View {
        let subtitle = cacheReadTokens.map { "缓存读 \(MetricFormatters.formatTokens($0))" } ?? "—"
        return DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 6) {
                Text("缓存命中")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                VStack(alignment: .leading, spacing: 6) {
                    Text(valueText)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    GeometryReader { proxy in
                        let w = max(0, proxy.size.width)
                        let fillW = ratio > 0 ? max(4, w * ratio) : 0
                        ZStack(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(PanelMetrics.trackFillOpacity(reduceTransparency: store.reduceTransparency)))
                                .frame(height: 5)
                            if fillW > 0 {
                                Capsule(style: .continuous)
                                    .fill(Color.accentColor)
                                    .frame(width: min(w, fillW), height: 5)
                            }
                        }
                    }
                    .frame(height: 6)
                }
                .frame(height: 32, alignment: .bottomLeading)

                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        }
        .hoverCard(tooltip)
    }

    private func overviewCostTooltip(summary: OverviewSummary, sourceFilter: OverviewSourceFilter) -> String {
        var lines: [String] = ["API 估算 · 订阅非实付"]
        if sourceFilter.includesOcx {
            lines.append("ocx 原生：\(MetricFormatters.formatCostUsd(summary.ocxNativeCostUsd))")
            lines.append("价目表补算：\(MetricFormatters.formatCostUsd(summary.supplementedCostUsd))")
        }
        if sourceFilter.includesCodex {
            lines.append("Codex 原生：\(MetricFormatters.formatCostUsd(summary.codexEstimatedCostUsd))")
        }
        if sourceFilter.includesClaude {
            lines.append("Claude Code：\(MetricFormatters.formatCostUsd(summary.claudeEstimatedCostUsd))")
            if sourceFilter == .claude {
                lines.append("缓存写入按 5m 价 · 上下文未分段")
            }
        }
        if sourceFilter.includesAgy {
            lines.append("Antigravity：\(MetricFormatters.formatCostUsd(summary.agyEstimatedCostUsd))")
        }
        if let actual = summary.actualSpendUsd, actual >= 0, sourceFilter.includesOcx {
            lines.append("其中实付（DeepSeek）：\(MetricFormatters.formatCostUsd(actual))")
        }
        if summary.excludedRequests > 0 {
            lines.append("已排除 \(MetricFormatters.formatTokensExact(Int64(summary.excludedRequests))) 个无法计费的请求")
        }
        if let cost = summary.estimatedCostUsd, cost.isFinite, summary.activeDays > 0 {
            let avg = cost / Double(summary.activeDays)
            let prefix = CostDisplayHelper.isPureActualOverviewSpend(summary) ? "" : "~"
            lines.append("活跃日均（\(summary.activeDays) 天）：\(prefix)\(MetricFormatters.formatCostUsd(avg))")
        }
        if summary.unpricedTokens > 0 {
            lines.append("未定价 token：\(MetricFormatters.formatTokensTooltip(summary.unpricedTokens))")
        }
        return lines.joined(separator: "\n")
    }

    private func statsStrip(report: OverviewReport) -> some View {
        let summary = report.summary
        let sourceFilter = report.sourceFilter
        let measuredText = sourceFilter == .claude
            ? "—"
            : MetricFormatters.formatTokensExact(Int64(summary.measuredRequests))
        let coverageText = summary.requests > 0 ? MetricFormatters.formatPercent(summary.coverageRatio) : "—"
        let coverageTooltip = Self.buildCoverageTooltip(
            valueText: coverageText,
            breakdown: report.coverageBreakdown,
            includesOcx: sourceFilter.includesOcx
        )
        let speedText = summary.throughputTokensPerSec.map { String(format: "%.1f", $0) } ?? "—"
        let speedTooltip: String = {
            if summary.timedOutputTokens > 0 && summary.timedDurationMs > 0 {
                let sec = Double(summary.timedDurationMs) / 1000.0
                return "含首 token 等待\n计时输出：\(MetricFormatters.formatTokensTooltip(summary.timedOutputTokens))\n计时总长：\(String(format: "%.1f", sec)) 秒"
            }
            return "含首 token 等待"
        }()

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                statStripItem(
                    label: "已计量",
                    value: measuredText
                )
                if sourceFilter.includesOcx {
                    statStripItem(
                        label: "覆盖率",
                        value: coverageText,
                        tooltip: coverageTooltip
                    )
                }
                statStripItem(
                    label: "缓存写入",
                    value: MetricFormatters.formatTokens(summary.cacheWriteTokens),
                    tooltip: MetricFormatters.formatTokensTooltip(summary.cacheWriteTokens)
                )
                statStripItem(
                    label: "输出 tok/s",
                    value: speedText,
                    tooltip: speedTooltip
                )
                statStripItem(
                    label: "活跃天数",
                    value: "\(summary.activeDays)"
                )
            }
            .padding(.horizontal, 2)
        }
    }

    private func statStripItem(label: String, value: String, tooltip: String? = nil) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
        }
        .hoverCard(tooltip ?? "")
    }
}

private struct SparklineShape: Shape {
    let points: [OverviewSparklinePoint]

    func path(in rect: CGRect) -> Path {
        let plotted = plottedPoints(in: rect.insetBy(dx: 0, dy: 1))
        guard plotted.count >= 2 else { return Path() }
        let tangents = Self.monotoneTangents(for: plotted)
        var path = Path()
        path.move(to: plotted[0])
        for index in 1..<plotted.count {
            let start = plotted[index - 1]
            let end = plotted[index]
            let third = (end.x - start.x) / 3
            path.addCurve(
                to: end,
                control1: CGPoint(x: start.x + third, y: start.y + tangents[index - 1] * third),
                control2: CGPoint(x: end.x - third, y: end.y - tangents[index] * third)
            )
        }
        return path
    }

    private func plottedPoints(in rect: CGRect) -> [CGPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        let timeSpan = last.date.timeIntervalSince(first.date)
        let maxValue = points.map(\.value).max() ?? 0
        let minValue = min(0, points.map(\.value).min() ?? 0)
        let valueSpan = maxValue - minValue
        return points.map { point in
            let xFraction = timeSpan > 0 ? point.date.timeIntervalSince(first.date) / timeSpan : 0
            let yFraction = valueSpan > 0 ? (point.value - minValue) / valueSpan : 0
            return CGPoint(
                x: rect.minX + CGFloat(xFraction) * rect.width,
                y: rect.maxY - CGFloat(yFraction) * rect.height
            )
        }
    }

    private static func monotoneTangents(for plotted: [CGPoint]) -> [CGFloat] {
        let secants = zip(plotted, plotted.dropFirst()).map { start, end in
            end.x > start.x ? (end.y - start.y) / (end.x - start.x) : 0
        }
        var tangents = [secants[0]]
        for index in 1..<secants.count {
            let before = secants[index - 1]
            let after = secants[index]
            tangents.append(before * after > 0 ? 2 * before * after / (before + after) : 0)
        }
        tangents.append(secants[secants.count - 1])
        return tangents
    }
}

private struct OverviewDailyActivityCard: View {
    let chartData: OverviewChartData
    let rangeTotalTokens: Int64
    let range: UsageRange
    let sourceFilter: OverviewSourceFilter
    let timeZone: TimeZone
    let reduceTransparency: Bool
    @Binding var activityMode: OverviewActivityMode

    @State private var hoveredActivityDay: OverviewDayPoint?
    @State private var hoveredActivityWeek: PanelWeeklyBucket?
    @State private var chartPlotWidth: CGFloat = 600

    var body: some View {
        let hideRequests = (sourceFilter == .claude)
        let headerSummary: String = {
            if let week = hoveredActivityWeek, activityMode == .bar, range == .all {
                let startYMD = TimestampNormalizer.dayString(from: week.weekStart, timeZone: timeZone)
                let endYMD = TimestampNormalizer.dayString(from: week.weekEnd, timeZone: timeZone)
                let costStr = week.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
                if hideRequests {
                    return "\(startYMD) – \(endYMD) · \(MetricFormatters.formatTokens(week.totalTokens)) · \(costStr)"
                }
                return "\(startYMD) – \(endYMD) · \(MetricFormatters.formatTokens(week.totalTokens)) · \(MetricFormatters.formatTokensExact(Int64(week.requests))) 次 · \(costStr)"
            }
            if let day = hoveredActivityDay {
                let costStr = day.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
                if hideRequests {
                    return "\(day.date) · \(MetricFormatters.formatTokens(day.totalTokens)) · \(costStr)"
                }
                return "\(day.date) · \(MetricFormatters.formatTokens(day.totalTokens)) · \(MetricFormatters.formatTokensExact(Int64(day.requests))) 次 · \(costStr)"
            }
            if activityMode == .calendar {
                if chartData.heatmap.isAnchoredToSourceSpan, let span = chartData.heatmap.windowSpan {
                    return "\(span.start) – \(span.end) 共 \(MetricFormatters.formatTokens(chartData.heatmap.visibleTotalTokens))"
                }
                let prefix = range == .all ? "近 12 个月共" : "此期间共"
                return "\(prefix) \(MetricFormatters.formatTokens(chartData.heatmap.visibleTotalTokens))"
            }
            return "此期间共 \(MetricFormatters.formatTokens(rangeTotalTokens))"
        }()

        let avgLegendLabel: String? = {
            guard activityMode == .bar else { return nil }
            switch range {
            case .all: return "4 周均值"
            case .thirtyDays: return "7 日均值"
            case .sevenDays, .today: return nil
            }
        }()

        DetailCard(reduceTransparency: reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("每日活动")
                        .font(.system(size: 14, weight: .semibold))

                    Text(headerSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 8)

                    Picker("视图", selection: $activityMode) {
                        ForEach(OverviewActivityMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 110)
                }

                if activityMode == .bar {
                    HStack {
                        Spacer(minLength: 0)
                        trendLegend(avgLabel: avgLegendLabel)
                    }
                }

                switch activityMode {
                case .calendar:
                    OverviewActivityHeatmap(
                        model: chartData.heatmap,
                        range: range,
                        reduceTransparency: reduceTransparency,
                        hideRequestCounts: hideRequests,
                        hoveredDay: $hoveredActivityDay
                    )
                case .bar:
                    if range == .all {
                        weeklyBarChart(trend: chartData.trendData, hideRequests: hideRequests)
                    } else {
                        dailyBarChart(trend: chartData.trendData, range: range, hideRequests: hideRequests)
                    }
                }
            }
        }
        .onChange(of: range) { _, _ in
            hoveredActivityDay = nil
            hoveredActivityWeek = nil
        }
        .onChange(of: sourceFilter) { _, _ in
            hoveredActivityDay = nil
            hoveredActivityWeek = nil
        }
        .onChange(of: activityMode) { _, _ in
            hoveredActivityDay = nil
            hoveredActivityWeek = nil
        }
    }

    private func trendLegend(avgLabel: String?) -> some View {
        HStack(spacing: 8) {
            ForEach(ModelFamily.allCases, id: \.self) { family in
                HStack(spacing: 4) {
                    Circle()
                        .fill(ModelFamilyStyle.color(for: family))
                        .frame(width: 6, height: 6)
                    Text(family.displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }

            if let avgLabel {
                HStack(spacing: 4) {
                    ZStack(alignment: .trailing) {
                        Capsule()
                            .fill(Color.primary.opacity(0.85))
                            .frame(width: 12, height: 1.5)
                        Circle()
                            .fill(Color.primary.opacity(0.85))
                            .frame(width: 4, height: 4)
                    }
                    Text(avgLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
        }
    }

    @ViewBuilder
    private func weeklyBarChart(trend: PanelUsageVisualData, hideRequests: Bool) -> some View {
        let chartHeight: CGFloat = 178
        if trend.weeklyBarPoints.isEmpty {
            Text("该范围暂无日活动数据")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .center)
        } else {
            let weekCount = max(1, trend.weeklyBuckets.count)
            let barWidth = max(4.0, min(26.0, (max(240.0, chartPlotWidth) / CGFloat(weekCount)) * 0.65))
            let domainStart = trend.weeklyBuckets.first?.weekStart
            let domainEnd: Date? = trend.weeklyBuckets.last.map { bucket in
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = timeZone
                return cal.date(byAdding: .day, value: 1, to: bucket.weekEnd) ?? bucket.weekEnd
            }
            let slots = trend.weeklyBuckets.map { (id: $0.id, date: $0.weekCenter, totalTokens: $0.totalTokens) }
            let avgValues = trend.fourWeekAveragePoints.map(\.averageTokens)
            let yUpper = PanelUsageVisualData.barChartYUpperBound(
                barTotals: slots.map(\.totalTokens),
                movingAverageValues: avgValues,
                headroomFactor: 1.24
            )
            let barLabels = PanelUsageVisualData.buildBarTopLabels(
                slots: slots,
                movingAverageValues: avgValues,
                yUpperBound: yUpper,
                plotHeight: chartHeight - 28
            )

            let baseChart = Chart {
                ForEach(trend.weeklyBarPoints) { point in
                    BarMark(
                        x: .value("周", point.weekCenter),
                        y: .value("Token", Double(point.tokens)),
                        width: .fixed(barWidth)
                    )
                    .foregroundStyle(by: .value("家族", point.family.displayName))
                }

                ForEach(trend.fourWeekAveragePoints) { avg in
                    LineMark(
                        x: .value("周", avg.date),
                        y: .value("4 周均值", avg.averageTokens)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.primary.opacity(0.85))
                }

                if let last = trend.fourWeekAveragePoints.last {
                    PointMark(
                        x: .value("周", last.date),
                        y: .value("4 周均值", last.averageTokens)
                    )
                    .symbolSize(16)
                    .foregroundStyle(Color.primary.opacity(0.85))
                }

                ForEach(barLabels) { label in
                    PointMark(
                        x: .value("周", label.date),
                        y: .value("Token", label.yAnchor)
                    )
                    .opacity(0)
                    .annotation(position: .top, alignment: .center, spacing: 2) {
                        Text(MetricFormatters.formatTokens(label.totalTokens))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .chartForegroundStyleScale([
                ModelFamily.claude.displayName: ModelFamilyStyle.color(for: .claude),
                ModelFamily.gpt.displayName: ModelFamilyStyle.color(for: .gpt),
                ModelFamily.gemini.displayName: ModelFamilyStyle.color(for: .gemini),
                ModelFamily.other.displayName: ModelFamilyStyle.color(for: .other)
            ])
            .chartLegend(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel {
                        if let num = value.as(Double.self) {
                            Text(MetricFormatters.formatTokens(fromDouble: num))
                                .font(.system(size: 10))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: min(8, max(3, weekCount)))) { value in
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(DateParsingHelper.formatLocalMonthDay(date, timeZone: timeZone))
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .fixedSize()
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                let dateAtCursor: Date?
                                if let plotFrame = proxy.plotFrame {
                                    let frame = geo[plotFrame]
                                    let relX = location.x - frame.origin.x
                                    dateAtCursor = (relX >= 0 && relX <= frame.size.width)
                                        ? proxy.value(atX: relX, as: Date.self)
                                        : nil
                                } else {
                                    dateAtCursor = proxy.value(atX: location.x, as: Date.self)
                                }
                                if let dateAtCursor {
                                    hoveredActivityWeek = closestWeek(to: dateAtCursor, buckets: trend.weeklyBuckets)
                                } else {
                                    hoveredActivityWeek = nil
                                }
                            case .ended:
                                hoveredActivityWeek = nil
                            }
                        }
                        .hoverCard(weekHoveredTooltip(hideRequests: hideRequests))
                }
            }

            Group {
                if let domainStart, let domainEnd {
                    if let yUpper {
                        baseChart
                            .chartYScale(domain: 0 ... yUpper)
                            .chartXScale(domain: domainStart ... domainEnd, range: .plotDimension(startPadding: 12, endPadding: 20))
                            .frame(height: chartHeight)
                    } else {
                        baseChart
                            .chartXScale(domain: domainStart ... domainEnd, range: .plotDimension(startPadding: 12, endPadding: 20))
                            .frame(height: chartHeight)
                    }
                } else if let yUpper {
                    baseChart
                        .chartYScale(domain: 0 ... yUpper)
                        .frame(height: chartHeight)
                } else {
                    baseChart
                        .frame(height: chartHeight)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                if newWidth > 0 {
                    chartPlotWidth = newWidth
                }
            }
        }
    }

    @ViewBuilder
    private func dailyBarChart(trend: PanelUsageVisualData, range: UsageRange, hideRequests: Bool) -> some View {
        let chartHeight: CGFloat = 178
        if trend.dailyBarPoints.isEmpty {
            Text("该范围暂无日活动数据")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .center)
        } else {
            let avgPoints = (range == .thirtyDays) ? trend.sevenDayAveragePoints : []
            let domainStart = trend.dailyDomainStart
            let domainEnd = trend.dailyDomainEnd
            let xDomainEnd: Date? = domainEnd.map { end in
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = timeZone
                return cal.date(byAdding: .day, value: 1, to: end) ?? end
            }
            let slots = trend.dailyBuckets.map { (id: $0.id, date: $0.date, totalTokens: $0.totalTokens) }
            let avgValues = avgPoints.map(\.averageTokens)
            let yUpper = PanelUsageVisualData.barChartYUpperBound(
                barTotals: slots.map(\.totalTokens),
                movingAverageValues: avgValues,
                headroomFactor: 1.24
            )
            let barLabels = PanelUsageVisualData.buildBarTopLabels(
                slots: slots,
                movingAverageValues: avgValues,
                yUpperBound: yUpper,
                plotHeight: chartHeight - 28
            )

            let baseChart = Chart {
                ForEach(trend.dailyBarPoints) { point in
                    BarMark(
                        x: .value("日期", point.date, unit: .day),
                        y: .value("Token", Double(point.tokens))
                    )
                    .foregroundStyle(by: .value("家族", point.family.displayName))
                }

                if !avgPoints.isEmpty {
                    ForEach(avgPoints) { avg in
                        LineMark(
                            x: .value("日期", avg.date, unit: .day),
                            y: .value("7 日均值", avg.averageTokens)
                        )
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Color.primary.opacity(0.85))
                    }

                    if let last = avgPoints.last {
                        PointMark(
                            x: .value("日期", last.date, unit: .day),
                            y: .value("7 日均值", last.averageTokens)
                        )
                        .symbolSize(16)
                        .foregroundStyle(Color.primary.opacity(0.85))
                    }
                }

                ForEach(barLabels) { label in
                    PointMark(
                        x: .value("日期", label.date, unit: .day),
                        y: .value("Token", label.yAnchor)
                    )
                    .opacity(0)
                    .annotation(position: .top, alignment: .center, spacing: 2) {
                        Text(MetricFormatters.formatTokens(label.totalTokens))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .chartForegroundStyleScale([
                ModelFamily.claude.displayName: ModelFamilyStyle.color(for: .claude),
                ModelFamily.gpt.displayName: ModelFamilyStyle.color(for: .gpt),
                ModelFamily.gemini.displayName: ModelFamilyStyle.color(for: .gemini),
                ModelFamily.other.displayName: ModelFamilyStyle.color(for: .other)
            ])
            .chartLegend(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel {
                        if let num = value.as(Double.self) {
                            Text(MetricFormatters.formatTokens(fromDouble: num))
                                .font(.system(size: 10))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: range == .sevenDays ? 7 : 8)) { value in
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(DateParsingHelper.formatLocalMonthDay(date, timeZone: timeZone))
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .fixedSize()
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                let dateAtCursor: Date?
                                if let plotFrame = proxy.plotFrame {
                                    let frame = geo[plotFrame]
                                    let relX = location.x - frame.origin.x
                                    dateAtCursor = (relX >= 0 && relX <= frame.size.width)
                                        ? proxy.value(atX: relX, as: Date.self)
                                        : nil
                                } else {
                                    dateAtCursor = proxy.value(atX: location.x, as: Date.self)
                                }
                                if let dateAtCursor {
                                    let ymd = TimestampNormalizer.dayString(from: dateAtCursor, timeZone: timeZone)
                                    hoveredActivityDay = trend.dayByYMD[ymd] ?? OverviewDayPoint(
                                        date: ymd,
                                        requests: 0,
                                        measuredRequests: 0,
                                        totalTokens: 0,
                                        estimatedCostUsd: nil,
                                        tokensByFamily: [:]
                                    )
                                } else {
                                    hoveredActivityDay = nil
                                }
                            case .ended:
                                hoveredActivityDay = nil
                            }
                        }
                        .hoverCard(barHoveredTooltip(hideRequests: hideRequests))
                }
            }

            if let domainStart, let xDomainEnd {
                if let yUpper {
                    baseChart
                        .chartYScale(domain: 0 ... yUpper)
                        .chartXScale(domain: domainStart ... xDomainEnd, range: .plotDimension(startPadding: 12, endPadding: 20))
                        .frame(height: chartHeight)
                } else {
                    baseChart
                        .chartXScale(domain: domainStart ... xDomainEnd, range: .plotDimension(startPadding: 12, endPadding: 20))
                        .frame(height: chartHeight)
                }
            } else if let yUpper {
                baseChart
                    .chartYScale(domain: 0 ... yUpper)
                    .frame(height: chartHeight)
            } else {
                baseChart
                    .frame(height: chartHeight)
            }
        }
    }

    private func closestWeek(to date: Date, buckets: [PanelWeeklyBucket]) -> PanelWeeklyBucket? {
        if let containing = buckets.first(where: { date >= $0.weekStart && date <= $0.weekEnd.addingTimeInterval(86_399) }) {
            return containing
        }
        return buckets.min(by: { abs($0.weekCenter.timeIntervalSince(date)) < abs($1.weekCenter.timeIntervalSince(date)) })
    }

    private func barHoveredTooltip(hideRequests: Bool) -> String {
        guard let day = hoveredActivityDay else { return "" }
        let tokText = MetricFormatters.formatTokensTooltip(day.totalTokens)
        let costText = day.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
        if hideRequests {
            return "\(day.date)\nToken：\(tokText)\nAPI 估算：\(costText)"
        }
        let reqText = MetricFormatters.formatTokensExact(Int64(day.requests))
        return "\(day.date)\nToken：\(tokText)\n请求：\(reqText)\nAPI 估算：\(costText)"
    }

    private func weekHoveredTooltip(hideRequests: Bool) -> String {
        guard let week = hoveredActivityWeek else { return "" }
        let startYMD = TimestampNormalizer.dayString(from: week.weekStart, timeZone: timeZone)
        let endYMD = TimestampNormalizer.dayString(from: week.weekEnd, timeZone: timeZone)
        let tokText = MetricFormatters.formatTokensTooltip(week.totalTokens)
        let costText = week.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
        if hideRequests {
            return "\(startYMD) – \(endYMD)\nToken：\(tokText)\nAPI 估算：\(costText)"
        }
        let reqText = MetricFormatters.formatTokensExact(Int64(week.requests))
        return "\(startYMD) – \(endYMD)\nToken：\(tokText)\n请求：\(reqText)\nAPI 估算：\(costText)"
    }
}

private enum BreakdownTableMetrics {
    static let headerHeight: CGFloat = 28
    static let verticalInset: CGFloat = 5
    static let singleLineCellHeight: CGFloat = 20
    static let singleLineRowHeight: CGFloat = 28
    static let collapsedItemLimit: Int = 10
}

private struct OverviewBreakdownSection: View {
    let report: OverviewReport
    let showAllTabs: Bool
    let hideEmptyColumns: Bool
    let reduceTransparency: Bool
    @Binding var breakdownTab: OverviewBreakdownTab
    @Binding var searchText: String

    @State private var expandedModelIDs: Set<String> = []
    @State private var collapsedSingleSearchIDs: Set<String> = []
    @State private var showsAllItems = false

    @State private var modelSortOrder = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]
    @State private var providerSortOrder = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]
    @State private var accountSortOrder = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]
    @State private var appSortOrder = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]

    var body: some View {
        let activeTab: OverviewBreakdownTab = showAllTabs ? breakdownTab : .models

        DetailCard(reduceTransparency: reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    if showAllTabs {
                        Picker("明细", selection: $breakdownTab) {
                            ForEach(OverviewBreakdownTab.allCases) { tab in
                                Text(tab.title).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 260)
                    } else {
                        Text("模型")
                            .font(.system(size: 14, weight: .semibold))
                    }

                    Spacer()

                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("搜索名称…", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .frame(width: 155)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                }

                switch activeTab {
                case .models:
                    breakdownTable(
                        tabKey: activeTab.rawValue,
                        rows: report.models,
                        sortOrder: $modelSortOrder,
                        showLogos: false,
                        useDisclosure: true,
                        emptyMessage: "暂无模型明细"
                    )
                case .providers:
                    breakdownTable(
                        tabKey: activeTab.rawValue,
                        rows: report.providers,
                        sortOrder: $providerSortOrder,
                        showLogos: true,
                        useDisclosure: false,
                        emptyMessage: "暂无提供方明细"
                    )
                case .accounts:
                    breakdownTable(
                        tabKey: activeTab.rawValue,
                        rows: report.accounts,
                        sortOrder: $accountSortOrder,
                        showLogos: false,
                        useDisclosure: false,
                        emptyMessage: (report.sourceFilter == .ocx || report.sourceFilter == .all)
                            ? "暂无账号池明细"
                            : "\(report.sourceFilter.displayTitle) 无账号池维度"
                    )
                case .apps:
                    breakdownTable(
                        tabKey: activeTab.rawValue,
                        rows: report.apps,
                        sortOrder: $appSortOrder,
                        showLogos: true,
                        useDisclosure: false,
                        emptyMessage: "暂无应用明细"
                    )
                }
            }
        }
        .onChange(of: searchText) { _, _ in
            collapsedSingleSearchIDs.removeAll()
        }
    }

    @ViewBuilder
    private func breakdownTable(
        tabKey: String,
        rows: [OverviewBreakdownRow],
        sortOrder: Binding<[KeyPathComparator<OverviewTableItem>]>,
        showLogos: Bool,
        useDisclosure: Bool,
        emptyMessage: String
    ) -> some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentSort = sortOrder.wrappedValue
        let columnVisibility = BreakdownColumnVisibility.resolve(
            report: report,
            rows: rows,
            hideEmptyColumns: hideEmptyColumns
        )
        let items = rows
            .map { OverviewTableItem.make(from: $0, sortOrder: currentSort) }
            .filter { item in
                guard !query.isEmpty else { return true }
                return item.matchesSelf(query: query) || !item.matchingChildren(query: query).isEmpty
            }
            .sorted(using: currentSort)

        if items.isEmpty {
            Text(rows.isEmpty ? emptyMessage : "无匹配结果")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 72, alignment: .center)
        } else {
            let shownItems = showsAllItems ? items : Array(items.prefix(BreakdownTableMetrics.collapsedItemLimit))
            let visibleRows: [OverviewTableItem] = {
                var list: [OverviewTableItem] = []
                for parent in shownItems {
                    list.append(parent)
                    if supportsDisclosure(for: parent, useDisclosure: useDisclosure, query: query),
                       isRowExpanded(parent, query: query) {
                        list.append(contentsOf: parent.children)
                    }
                }
                return list
            }()
            let rowsHeight = CGFloat(visibleRows.count) * BreakdownTableMetrics.singleLineRowHeight
            let tableHeight = BreakdownTableMetrics.headerHeight + 2 * BreakdownTableMetrics.verticalInset + rowsHeight

            VStack(spacing: 6) {
                Table(of: OverviewTableItem.self, sortOrder: sortOrder) {
                    TableColumn("名称", value: \.displayName) { row in
                        breakdownNameCell(row: row, showLogos: showLogos, query: query)
                            .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                    }
                    .width(min: 112, ideal: 176, max: 240)

                    TableColumn("占比", value: \.shareRatio) { row in
                        HStack(spacing: 3) {
                            GeometryReader { proxy in
                                let w = max(0, proxy.size.width)
                                let clamped = min(max(row.shareRatio, 0), 1)
                                let fillW = clamped > 0 ? max(3, w * clamped) : 0
                                ZStack(alignment: .leading) {
                                    Capsule(style: .continuous)
                                        .fill(Color.primary.opacity(PanelMetrics.trackFillOpacity(reduceTransparency: reduceTransparency)))
                                        .frame(height: 5)
                                    if fillW > 0 {
                                        Capsule(style: .continuous)
                                            .fill(row.family.map(ModelFamilyStyle.color(for:)) ?? Color.accentColor)
                                            .frame(width: min(w, fillW), height: 5)
                                    }
                                }
                                .frame(maxHeight: .infinity)
                            }
                            .frame(width: 20, height: 10)

                            Text(MetricFormatters.formatPercent(row.shareRatio))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(width: 32, alignment: .trailing)
                        }
                        .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                    }
                    .width(min: 54, ideal: 56, max: 66)

                    TableColumn("Token 数", value: \.totalTokens) { row in
                        Text(MetricFormatters.formatTokens(row.totalTokens))
                            .monospacedDigit()
                            .lineLimit(1)
                            .hoverCard(MetricFormatters.formatTokensTooltip(row.totalTokens))
                            .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                    }
                    .width(min: 66, ideal: 68, max: 80)

                    TableColumn("API 估算", value: \.sortableCost) { row in
                        Text(CostDisplayHelper.modelCostLabel(
                            totalCost: row.estimatedCostUsd,
                            actualSpend: row.actualSpendUsd,
                            supplementedCost: row.supplementedCostUsd
                        ))
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                        .hoverCard(CostDisplayHelper.modelCostTooltip(
                            totalCost: row.estimatedCostUsd,
                            supplementedCost: row.supplementedCostUsd,
                            actualSpend: row.actualSpendUsd,
                            unpricedTokens: row.unpricedTokens,
                            isFree: row.isFree,
                            excludedRequests: row.excludedRequests
                        ))
                    }
                    .width(min: 56, ideal: 60, max: 78)

                    if columnVisibility.showRequests {
                        TableColumn("请求数", value: \.requests) { row in
                            Text(formatRequestCellValue(count: row.requests, totalTokens: row.totalTokens, row: row))
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                        }
                        .width(min: 56, ideal: 58, max: 70)
                    }

                    if columnVisibility.showMeasuredRequests {
                        TableColumn("已计量", value: \.measuredRequests) { row in
                            Text(formatRequestCellValue(count: row.measuredRequests, totalTokens: row.totalTokens, row: row))
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                        }
                        .width(min: 56, ideal: 58, max: 70)
                    }

                    if columnVisibility.showThroughput {
                        TableColumn("输出 tok/s", value: \.sortableThroughput) { row in
                            Text(row.throughputTokensPerSec.map { String(format: "%.1f tok/s", $0) } ?? "—")
                                .monospacedDigit()
                                .lineLimit(1)
                                .hoverCard("含首 token 等待")
                                .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                        }
                        .width(min: 70, ideal: 72, max: 84)
                    }

                    if columnVisibility.showCacheHitRate {
                        TableColumn("命中率", value: \.cacheHitRate, comparator: NilLastOptionalDoubleComparator()) { row in
                            Text(MetricFormatters.formatPercent(row.cacheHitRate))
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: BreakdownTableMetrics.singleLineCellHeight, maxHeight: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                                .contentShape(Rectangle())
                                .hoverCard(Self.cacheHitRateTooltip(for: row))
                        }
                        .width(min: 48, ideal: 50, max: 62)
                    }
                } rows: {
                    ForEach(shownItems) { parent in
                        if supportsDisclosure(for: parent, useDisclosure: useDisclosure, query: query) {
                            DisclosureTableRow(parent, isExpanded: Binding(
                                get: { isRowExpanded(parent, query: query) },
                                set: { isExpanded in
                                    setRowExpanded(isExpanded, for: parent, query: query)
                                }
                            )) {
                                ForEach(parent.children) { child in
                                    TableRow(child)
                                }
                            }
                        } else {
                            TableRow(parent)
                        }
                    }
                }
                .id("\(tabKey)-\(columnVisibility.showRequests)-\(columnVisibility.showMeasuredRequests)-\(columnVisibility.showThroughput)-\(columnVisibility.showCacheHitRate)")
                .frame(height: tableHeight)
                .scrollDisabled(true)

                if items.count > BreakdownTableMetrics.collapsedItemLimit {
                    Button {
                        showsAllItems.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text(showsAllItems ? "收起" : "显示全部 \(items.count) 项")
                            Image(systemName: showsAllItems ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func formatRequestCellValue(count: Int, totalTokens: Int64, row: OverviewTableItem) -> String {
        if report.sourceFilter == .claude {
            return "—"
        }
        if count == 0 && totalTokens > 0 && row.requests == 0 {
            return "—"
        }
        return MetricFormatters.formatTokensExact(Int64(count))
    }

    private func supportsDisclosure(
        for parent: OverviewTableItem,
        useDisclosure: Bool,
        query: String
    ) -> Bool {
        guard useDisclosure else { return false }
        if parent.children.count > 1 {
            return true
        }
        return !query.isEmpty && parent.children.count == 1 && !parent.matchingChildren(query: query).isEmpty
    }

    private func isRowExpanded(_ parent: OverviewTableItem, query: String) -> Bool {
        if !query.isEmpty && parent.children.count == 1 && !parent.matchingChildren(query: query).isEmpty {
            return !collapsedSingleSearchIDs.contains(parent.id)
        }
        return expandedModelIDs.contains(parent.id)
    }

    private func setRowExpanded(_ isExpanded: Bool, for parent: OverviewTableItem, query: String) {
        if !query.isEmpty && parent.children.count == 1 && !parent.matchingChildren(query: query).isEmpty {
            if isExpanded {
                collapsedSingleSearchIDs.remove(parent.id)
            } else {
                collapsedSingleSearchIDs.insert(parent.id)
            }
        } else {
            if isExpanded {
                expandedModelIDs.insert(parent.id)
            } else {
                expandedModelIDs.remove(parent.id)
            }
        }
    }

    @ViewBuilder
    private func breakdownNameCell(
        row: OverviewTableItem,
        showLogos: Bool,
        query: String
    ) -> some View {
        HStack(spacing: 6) {
            if row.isChild {
                Text(row.displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                if showLogos, let logo = SourceLogo.from(logoKey: row.logoKey) {
                    SourceLogoView(logo: logo, size: 15)
                } else if let family = row.family {
                    Circle()
                        .fill(ModelFamilyStyle.color(for: family))
                        .frame(width: 6, height: 6)
                }

                Text(row.displayName)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)

                if row.children.count > 1 {
                    Text("\(row.children.count) 源")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
                } else if !query.isEmpty,
                          let matchedSingle = row.matchingChildren(query: query).first,
                          !row.matchesSelf(query: query) {
                    Text(matchedSingle.displayName)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .hoverCard(breakdownNameTooltip(for: row))
    }

    private func breakdownNameTooltip(for row: OverviewTableItem) -> String {
        var lines: [String] = [row.displayName]
        if let subtitle = row.subtitle, !subtitle.isEmpty, subtitle != row.displayName {
            lines.append("标识：\(subtitle)")
        }
        if row.isAmbiguous {
            lines.append("共用同一日志标签的多个账号已合并统计")
        }
        if report.sourceFilter == .claude || (row.requests == 0 && row.totalTokens > 0) {
            lines.append("Token：\(MetricFormatters.formatTokensTooltip(row.totalTokens))")
        } else {
            lines.append("请求：\(MetricFormatters.formatTokensExact(Int64(row.requests))) 次 · Token：\(MetricFormatters.formatTokensTooltip(row.totalTokens))")
        }
        if !row.isChild && !row.children.isEmpty {
            lines.append("来源：")
            for src in row.children {
                if src.requests == 0 && src.totalTokens > 0 {
                    lines.append("• \(src.displayName)：\(MetricFormatters.formatTokensTooltip(src.totalTokens))")
                } else {
                    lines.append("• \(src.displayName)：\(MetricFormatters.formatTokensExact(Int64(src.requests))) 次 · \(MetricFormatters.formatTokensTooltip(src.totalTokens))")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func cacheHitRateTooltip(for row: OverviewTableItem) -> String {
        if row.cacheObservedInputTokens == nil && row.cacheReadTokens == 0 && row.cacheWriteTokens == 0 {
            return [
                "缓存读：—",
                "缓存写入：—",
                "可观测输入：—"
            ].joined(separator: "\n")
        }
        let observedText = row.cacheObservedInputTokens
            .flatMap { $0 > 0 ? MetricFormatters.formatTokensTooltip($0) : nil }
            ?? "—"
        return [
            "缓存读：\(MetricFormatters.formatTokensTooltip(row.cacheReadTokens))",
            "缓存写入：\(MetricFormatters.formatTokensTooltip(row.cacheWriteTokens))",
            "可观测输入：\(observedText)"
        ].joined(separator: "\n")
    }
}

private struct OverviewTableItem: Identifiable {
    let id: String
    let displayName: String
    let subtitle: String?
    let family: ModelFamily?
    let logoKey: String?
    let isAmbiguous: Bool
    let isFree: Bool
    let shareRatio: Double
    let totalTokens: Int64
    let cacheReadTokens: Int64
    let cacheWriteTokens: Int64
    let cacheObservedInputTokens: Int64?
    let cacheHitRate: Double?
    let estimatedCostUsd: Double?
    let supplementedCostUsd: Double
    let actualSpendUsd: Double?
    let unpricedTokens: Int64
    let excludedRequests: Int
    let requests: Int
    let measuredRequests: Int
    let throughputTokensPerSec: Double?
    let isChild: Bool
    let children: [OverviewTableItem]

    var sortableCost: Double { estimatedCostUsd ?? -1 }
    var sortableThroughput: Double { throughputTokensPerSec ?? -1 }

    func matchesSelf(query: String) -> Bool {
        displayName.localizedCaseInsensitiveContains(query)
            || (subtitle?.localizedCaseInsensitiveContains(query) ?? false)
    }

    func matchingChildren(query: String) -> [OverviewTableItem] {
        children.filter { $0.displayName.localizedCaseInsensitiveContains(query) }
    }

    static func make(
        from row: OverviewBreakdownRow,
        sortOrder: [KeyPathComparator<OverviewTableItem>]
    ) -> OverviewTableItem {
        let childItems = row.sources.map { src in
            OverviewTableItem(
                id: src.id,
                displayName: src.displayName,
                subtitle: nil,
                family: row.family,
                logoKey: nil,
                isAmbiguous: false,
                isFree: src.isFree,
                shareRatio: src.shareRatio,
                totalTokens: src.totalTokens,
                cacheReadTokens: src.cacheReadTokens,
                cacheWriteTokens: src.cacheWriteTokens,
                cacheObservedInputTokens: src.cacheObservedInputTokens,
                cacheHitRate: src.cacheHitRate,
                estimatedCostUsd: src.estimatedCostUsd,
                supplementedCostUsd: src.supplementedCostUsd,
                actualSpendUsd: src.actualSpendUsd,
                unpricedTokens: src.unpricedTokens,
                excludedRequests: src.excludedRequests,
                requests: src.requests,
                measuredRequests: src.measuredRequests,
                throughputTokensPerSec: src.throughputTokensPerSec,
                isChild: true,
                children: []
            )
        }
        .sorted(using: sortOrder)

        return OverviewTableItem(
            id: row.id,
            displayName: row.displayName,
            subtitle: row.subtitle,
            family: row.family,
            logoKey: row.logoKey,
            isAmbiguous: row.isAmbiguous,
            isFree: row.isFree,
            shareRatio: row.shareRatio,
            totalTokens: row.totalTokens,
            cacheReadTokens: row.cacheReadTokens,
            cacheWriteTokens: row.cacheWriteTokens,
            cacheObservedInputTokens: row.cacheObservedInputTokens,
            cacheHitRate: row.cacheHitRate,
            estimatedCostUsd: row.estimatedCostUsd,
            supplementedCostUsd: row.supplementedCostUsd,
            actualSpendUsd: row.actualSpendUsd,
            unpricedTokens: row.unpricedTokens,
            excludedRequests: row.excludedRequests,
            requests: row.requests,
            measuredRequests: row.measuredRequests,
            throughputTokensPerSec: row.throughputTokensPerSec,
            isChild: false,
            children: childItems
        )
    }
}
