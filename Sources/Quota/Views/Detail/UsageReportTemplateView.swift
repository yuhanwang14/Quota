import AppKit
import Charts
import QuotaCore
import QuotaDesign
import QuotaShared
import SwiftUI

private enum OverviewActivityMode: String, CaseIterable, Identifiable {
    case bar
    case calendar

    var id: String { rawValue }

    var localizedTitle: LocalizedStringResource {
        switch self {
        case .bar: return QuotaL10n.resource("detail.report.activity.mode.bar", table: "Detail")
        case .calendar: return QuotaL10n.resource("detail.report.activity.mode.calendar", table: "Detail")
        }
    }
}

private enum OverviewBreakdownTab: String, CaseIterable, Identifiable {
    case models
    case families
    case providers
    case accounts
    case apps

    var id: String { rawValue }

    var localizedTitle: LocalizedStringResource {
        switch self {
        case .models: return QuotaL10n.resource("detail.report.breakdown.tab.models", table: "Detail")
        case .families: return QuotaL10n.resource("detail.report.breakdown.tab.families", table: "Detail")
        case .providers: return QuotaL10n.resource("detail.report.breakdown.tab.providers", table: "Detail")
        case .accounts: return QuotaL10n.resource("detail.report.breakdown.tab.accounts", table: "Detail")
        case .apps: return QuotaL10n.resource("detail.report.breakdown.tab.apps", table: "Detail")
        }
    }
}

enum UsageTemplateEmptyBehavior {
    case placeholder(isRefreshing: Bool, error: SourceError?, emptyMessage: String, onRetry: () -> Void)
    case missingTokensLayout
}

struct UsageReportRangePicker: View {
    @Binding private var selection: UsageRange
    private let selectableRanges = UsageRange.allCases

    init?(selection: Binding<UsageRange>?) {
        guard let selection else { return nil }
        self._selection = selection
    }

    var body: some View {
        Picker(selection: $selection) {
            ForEach(selectableRanges, id: \.self) { item in
                Text(item.localizedTitle).tag(item)
            }
        } label: {
            Text("detail.report.picker.range", tableName: "Detail", bundle: .module)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

struct UsageReportTemplateView<NoticeBanners: View, BelowContent: View>: View {
    let store: AppStore
    let title: LocalizedStringResource
    let sourceFilter: OverviewSourceFilter
    let allowsSourceSelection: Bool
    let range: Binding<UsageRange>?
    var ocxSurface: Binding<UsageSurface>? = nil
    let showAllBreakdownTabs: Bool
    let emptyBehavior: UsageTemplateEmptyBehavior?
    let refreshHelp: String?
    let onRefresh: () -> Void
    @ViewBuilder let noticeBanners: NoticeBanners
    @ViewBuilder let belowTemplate: (OverviewReport?) -> BelowContent

    @AppStorage("overview.chart.7d") private var weekChart: OverviewActivityMode = .bar
    @AppStorage("overview.chart.30d") private var monthChart: OverviewActivityMode = .bar
    @AppStorage("overview.chart.all") private var historyChart: OverviewActivityMode = .calendar
    @State private var localFamilyFilter: ModelFamily?

    private func chartMode(for range: UsageRange) -> Binding<OverviewActivityMode> {
        switch range {
        case .today, .sevenDays: $weekChart
        case .thirtyDays: $monthChart
        case .all: $historyChart
        }
    }
    @State private var breakdownTab: OverviewBreakdownTab = .models
    @State private var searchText: String = ""
    @Environment(\.locale) private var locale

    init(
        store: AppStore,
        title: LocalizedStringResource,
        sourceFilter: OverviewSourceFilter,
        allowsSourceSelection: Bool = false,
        range: Binding<UsageRange>?,
        ocxSurface: Binding<UsageSurface>? = nil,
        showAllBreakdownTabs: Bool = false,
        emptyBehavior: UsageTemplateEmptyBehavior? = nil,
        refreshHelp: String? = nil,
        onRefresh: @escaping () -> Void,
        @ViewBuilder noticeBanners: () -> NoticeBanners = { EmptyView() },
        @ViewBuilder belowTemplate: @escaping (OverviewReport?) -> BelowContent
    ) {
        self.store = store
        self.title = title
        self.sourceFilter = sourceFilter
        self.allowsSourceSelection = allowsSourceSelection
        self.range = range
        self.ocxSurface = ocxSurface
        self.showAllBreakdownTabs = showAllBreakdownTabs
        self.emptyBehavior = emptyBehavior
        self.refreshHelp = refreshHelp
        self.onRefresh = onRefresh
        self.noticeBanners = noticeBanners()
        self.belowTemplate = belowTemplate
    }

    var body: some View {
        let currentSurface = ocxSurface?.wrappedValue ?? .all
        let targetKey = range.map {
            store.overviewCacheKey(range: $0.wrappedValue, sourceFilter: sourceFilter, ocxSurface: currentSurface)
        }
        let bundle = emptyBehavior == nil ? targetKey.flatMap { store.detailReportBundle(for: $0) } : nil
        let resolvedRefreshHelp = refreshHelp ?? QuotaL10n.string("detail.common.refresh_data", table: "Detail", locale: locale)

        DetailPageScaffold(title: title) {
            HStack(spacing: 8) {
                UsageReportRangePicker(selection: range)

                if allowsSourceSelection, store.visibleOverviewSourceFilters().count > 2 || sourceFilter != .all {
                    Picker(selection: Binding(
                        get: { store.detailOverviewSourceFilter },
                        set: { store.detailOverviewSourceFilter = $0 }
                    )) {
                        ForEach(store.visibleOverviewSourceFilters()) { item in
                            Text(item.localizedTitle).tag(item)
                        }
                    } label: {
                        Text("detail.report.picker.source", tableName: "Detail", bundle: .module)
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }

                if let ocxSurface {
                    Picker(selection: ocxSurface) {
                        Text("detail.report.surface.all", tableName: "Detail", bundle: .module).tag(UsageSurface.all)
                        Text(verbatim: "Codex").tag(UsageSurface.codex)
                        Text(verbatim: "Claude").tag(UsageSurface.claude)
                        Text(verbatim: "Grok").tag(UsageSurface.grok)
                    } label: {
                        Text("detail.report.picker.surface", tableName: "Detail", bundle: .module)
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .controlSize(.small)
                }

                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .controlSize(.regular)
                .hoverCard(resolvedRefreshHelp)
                .accessibilityLabel(Text("detail.common.refresh", tableName: "Detail", bundle: .module))
            }
        } content: {
            noticeBanners

            if range == nil {
                belowTemplate(nil)
            } else if let emptyBehavior {
                switch emptyBehavior {
                case .missingTokensLayout:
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

                if report.hasUsage {
                    metricCardsRow(report: report, chartData: chartData)
                    if report.summary.totalTokens > 0 || report.summary.requests > 0 {
                        statsStrip(report: report)
                        if report.range != .today, report.singleHistoryDay == nil, !report.days.isEmpty {
                            OverviewDailyActivityCard(
                                chartData: chartData,
                                rangeTotalTokens: report.summary.totalTokens,
                                range: report.range,
                                sourceFilter: report.sourceFilter,
                                hideRequests: report.requestEvidence != .complete,
                                timeZone: store.currentTimeZone(),
                                reduceTransparency: store.reduceTransparency,
                                activityMode: chartMode(for: report.range)
                            )
                        }
                        if !report.models.isEmpty || !bundle.familyUsage.isEmpty || !report.providers.isEmpty
                            || !report.apps.isEmpty || !report.accounts.isEmpty {
                            OverviewBreakdownSection(
                                report: report,
                                families: bundle.familyUsage,
                                showAllTabs: showAllBreakdownTabs,
                                hideEmptyColumns: true,
                                reduceTransparency: store.reduceTransparency,
                                breakdownTab: $breakdownTab,
                                searchText: $searchText,
                                familyFilter: allowsSourceSelection
                                    ? Binding(get: { store.overviewModelFamily }, set: { store.overviewModelFamily = $0 })
                                    : $localFamilyFilter
                            )
                            .id(currentSurface)
                        }
                    }
                } else {
                    emptyPeriod(report.range)
                }
                belowTemplate(report)
            } else {
                DetailCard(reduceTransparency: store.reduceTransparency) {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("detail.common.calculating", tableName: "Detail", bundle: .module)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
                }
                belowTemplate(nil)
            }
        }
        .onAppear {
            if let range, emptyBehavior == nil {
                store.ensureDetailReportCurrent(
                    range: range.wrappedValue,
                    sourceFilter: sourceFilter,
                    ocxSurface: currentSurface
                )
            }
        }
        .onChange(of: targetKey) { _, _ in
            if let range, emptyBehavior == nil {
                store.ensureDetailReportCurrent(
                    range: range.wrappedValue,
                    sourceFilter: sourceFilter,
                    ocxSurface: currentSurface
                )
            }
        }
    }

    @ViewBuilder
    private func emptyPeriod(_ range: UsageRange) -> some View {
        let status = allowsSourceSelection
            ? store.snapshot.emptyUsageState(for: range, filter: sourceFilter)
            : .noActivity
        if status == .noActivity {
            DetailCard(reduceTransparency: store.reduceTransparency) {
                Label {
                    Text("detail.report.no_period_data", tableName: "Detail", bundle: .module)
                } icon: {
                    Image(systemName: "chart.bar")
                }
                .foregroundStyle(.secondary)
            }
        } else if status == .loading,
                  !(sourceFilter.includesOcx && store.isSourceVisible(.ocx) && store.snapshot.usageState(for: range).isRefreshing) {
            ProgressView {
                Text("detail.common.calculating", tableName: "Detail", bundle: .module)
            }
            .controlSize(.small)
        }
    }

    private var collapsedNoTokenCard: some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            HStack {
                Text("detail.report.empty.no_daily_tokens", tableName: "Detail", bundle: .module)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(minHeight: 40, alignment: .leading)
        }
    }

    private func metricCardsRow(report: OverviewReport, chartData: OverviewChartData) -> some View {
        let minCardWidth = Self.fourColumnMinCardWidth(report: report, chartData: chartData, locale: locale)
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

    private static func fourColumnMinCardWidth(report: OverviewReport, chartData: OverviewChartData, locale: Locale) -> CGFloat {
        let s = report.summary
        let requestsUnavailable = report.requestEvidence == .unavailable
        let reqValue = requestsUnavailable ? "—" : MetricFormatters.formatTokensExact(Int64(s.requests))
        let activeKey = s.activeDays == 1 ? "detail.report.metric.active_days.one" : "detail.report.metric.active_days.other"
        let reqSub = report.singleHistoryDay ?? QuotaL10n.format(activeKey, table: "Detail", locale: locale, Int64(s.activeDays))
        let tokValue = MetricFormatters.formatTokens(s.totalTokens)
        let tokSub = QuotaL10n.format(
            "detail.report.metric.input_output",
            table: "Detail",
            locale: locale,
            MetricFormatters.formatTokens(s.inputTokens),
            MetricFormatters.formatTokens(s.outputTokens)
        )
        let costValue = CostDisplayHelper.panelSummaryCostText(s)
        let costSub = dailyAverageCostSubtitle(summary: s, locale: locale)
        let cacheHitRate = s.cacheHitRate
        let cacheValue = MetricFormatters.formatPercent(cacheHitRate)
        let cacheSub = QuotaL10n.format("detail.report.metric.cache_read_short", table: "Detail", locale: locale, MetricFormatters.formatTokens(s.cacheReadTokens))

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
            width(reqValue, font: valueFont) * 0.75 + (!requestsUnavailable && chartData.requestSparkline.count >= 2 ? sparklineSlot : 0),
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
        let activeKey = s.activeDays == 1 ? "detail.report.metric.active_days.one" : "detail.report.metric.active_days.other"
        let activeDaysSub = report.singleHistoryDay ?? QuotaL10n.format(activeKey, table: "Detail", locale: locale, Int64(s.activeDays))
        switch index {
        case 0:
            let requests = UsageRequestPresentation(report: report, locale: locale)
            metricCardWithSparkline(
                title: QuotaL10n.string(
                    report.requestEvidence == .partial ? "usage.requests.known" : "detail.report.metric.requests",
                    table: report.requestEvidence == .partial ? nil : "Detail",
                    locale: locale
                ),
                value: requests.value,
                subtitle: activeDaysSub,
                points: report.requestEvidence == .unavailable ? [] : chartData.requestSparkline,
                tooltip: requests.tooltip
            )
        case 1:
            let tokTooltip = [
                QuotaL10n.format("usage.tooltip.total_tokens", locale: locale, MetricFormatters.formatTokensTooltip(s.totalTokens)),
                QuotaL10n.format("usage.tooltip.input_tokens", locale: locale, MetricFormatters.formatTokensTooltip(s.inputTokens)),
                QuotaL10n.format("usage.tooltip.output_tokens", locale: locale, MetricFormatters.formatTokensTooltip(s.outputTokens)),
                QuotaL10n.format("detail.report.metric.cache_hit_line", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(s.cacheReadTokens)),
                QuotaL10n.format("usage.tooltip.cache_write", locale: locale, MetricFormatters.formatTokensTooltip(s.cacheWriteTokens))
            ].joined(separator: "\n")
            metricCardWithSparkline(
                title: QuotaL10n.string("detail.report.metric.total_tokens", table: "Detail", locale: locale),
                value: MetricFormatters.formatTokens(s.totalTokens),
                subtitle: QuotaL10n.format(
                    "detail.report.metric.input_output",
                    table: "Detail",
                    locale: locale,
                    MetricFormatters.formatTokens(s.inputTokens),
                    MetricFormatters.formatTokens(s.outputTokens)
                ),
                points: chartData.tokenSparkline,
                tooltip: tokTooltip
            )
        case 2:
            let costValueText = CostDisplayHelper.panelSummaryCostText(s)
            let costSubtitle = Self.dailyAverageCostSubtitle(summary: s, locale: locale)
            let costTooltip = overviewCostTooltip(summary: s, sourceFilter: report.sourceFilter)
            metricCardWithSparkline(
                title: QuotaL10n.string(CostDisplayHelper.isPureActualOverviewSpend(s) ? "usage.cost.actual_spend" : "usage.cost.api_estimate", locale: locale),
                value: costValueText,
                subtitle: costSubtitle,
                points: chartData.costSparkline,
                tooltip: costTooltip
            )
        default:
            let rate = s.cacheHitRate
            let rateText = MetricFormatters.formatPercent(rate)
            let cacheTooltip = Self.cacheTooltipText(for: s, rateText: rateText, locale: locale)
            cacheHitMetricCard(
                valueText: rateText,
                ratio: rate.map { min(max($0, 0), 1) } ?? 0,
                cacheReadTokens: s.cacheReadTokens,
                tooltip: cacheTooltip
            )
        }
    }

    private static func cacheTooltipText(for summary: OverviewSummary, rateText: String, locale: Locale) -> String {
        var lines = [
            QuotaL10n.format("detail.report.metric.cache_hit_pct", table: "Detail", locale: locale, rateText),
            QuotaL10n.format("usage.tooltip.cache_read", locale: locale, MetricFormatters.formatTokensTooltip(summary.cacheReadTokens))
        ]
        if let observedInput = summary.cacheObservedInputTokens, observedInput > 0 {
            lines.append(QuotaL10n.format("usage.tooltip.observed_input", locale: locale, MetricFormatters.formatTokensTooltip(observedInput)))
        }
        lines.append(QuotaL10n.format("detail.report.metric.input_total", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(summary.inputTokens)))
        lines.append(QuotaL10n.format("usage.tooltip.cache_write", locale: locale, MetricFormatters.formatTokensTooltip(summary.cacheWriteTokens)))
        return lines.joined(separator: "\n")
    }

    private static func dailyAverageCostSubtitle(summary: OverviewSummary, locale: Locale) -> String {
        guard let cost = summary.estimatedCostUsd, cost.isFinite, summary.activeDays > 0 else {
            return QuotaL10n.format("usage.summary.daily_avg", locale: locale, "—")
        }
        let avg = cost / Double(summary.activeDays)
        let formatted = avg == 0 ? "$0" : MetricFormatters.formatCostUsd(avg)
        let avgDisplay = avg == 0 || CostDisplayHelper.isPureActualOverviewSpend(summary) ? formatted : "~\(formatted)"
        return QuotaL10n.format("usage.summary.daily_avg", locale: locale, avgDisplay)
    }

    private static func formatOptionalRequestCount(_ count: Int?) -> String {
        guard let count else { return "—" }
        return MetricFormatters.formatTokensExact(Int64(count))
    }

    private static func buildCoverageTooltip(valueText: String, breakdown cb: OverviewCoverageBreakdown, includesOcx: Bool, locale: Locale) -> String {
        var lines = [QuotaL10n.format("detail.report.stats.coverage_pct", table: "Detail", locale: locale, valueText)]
        if includesOcx {
            lines.append(QuotaL10n.format("detail.report.stats.cov.reported", table: "Detail", locale: locale, formatOptionalRequestCount(cb.reportedRequestsOrNil)))
            lines.append(QuotaL10n.format("detail.report.stats.cov.estimated", table: "Detail", locale: locale, formatOptionalRequestCount(cb.estimatedRequestsOrNil)))
            lines.append(QuotaL10n.format("detail.report.stats.cov.unreported", table: "Detail", locale: locale, formatOptionalRequestCount(cb.unreportedRequestsOrNil)))
            lines.append(QuotaL10n.format("detail.report.stats.cov.unsupported", table: "Detail", locale: locale, formatOptionalRequestCount(cb.unsupportedRequestsOrNil)))
        }
        if cb.codexMeasuredRequests > 0 {
            lines.append(QuotaL10n.format("detail.report.stats.cov.codex_measured", table: "Detail", locale: locale, MetricFormatters.formatTokensExact(Int64(cb.codexMeasuredRequests))))
        }
        if cb.agyMeasuredSteps > 0 {
            let agyRes = QuotaL10n.resource(
                "detail.report.stats.cov.agy_measured",
                defaultValue: "agy Measured: \(Int64(cb.agyMeasuredSteps)) steps",
                table: "Detail"
            )
            lines.append(AppLocalization.string(agyRes, locale: locale))
        }
        if cb.unclassifiedRequests > 0 {
            lines.append(QuotaL10n.format("detail.report.stats.cov.unclassified", table: "Detail", locale: locale, MetricFormatters.formatTokensExact(Int64(cb.unclassifiedRequests))))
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
                Text(verbatim: title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(alignment: .bottom, spacing: 4) {
                    Text(verbatim: value)
                        .font(QuotaStyle.number(.title2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)

                    Spacer(minLength: 0)

                    if points.count >= 2 {
                        SparklineShape(points: points)
                            .stroke(
                                Color.accentColor.gradient,
                                style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                            )
                            .frame(width: 44, height: 26)
                    } else {
                        Color.clear
                            .frame(width: 44, height: 26)
                    }
                }

                Text(verbatim: subtitle)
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
        let subtitle = cacheReadTokens.map {
            QuotaL10n.format("detail.report.metric.cache_read_short", table: "Detail", locale: locale, MetricFormatters.formatTokens($0))
        } ?? "—"
        return DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 6) {
                Text("detail.report.metric.cache_hit_title", tableName: "Detail", bundle: .module)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: valueText)
                        .font(QuotaStyle.number(.title2))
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

                Text(verbatim: subtitle)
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
        var lines: [String] = [QuotaL10n.string("usage.cost_tooltip.api_estimate_header", locale: locale)]
        if sourceFilter.includesOcx {
            lines.append(QuotaL10n.format("usage.cost_tooltip.ocx_native", locale: locale, MetricFormatters.formatCostUsd(summary.ocxNativeCostUsd)))
            lines.append(QuotaL10n.format("usage.cost_tooltip.price_list_estimate", locale: locale, MetricFormatters.formatCostUsd(summary.supplementedCostUsd)))
        }
        if sourceFilter.includesCodex {
            lines.append(QuotaL10n.format("usage.cost_tooltip.codex_native", locale: locale, MetricFormatters.formatCostUsd(summary.codexEstimatedCostUsd)))
        }
        if sourceFilter.includesClaude {
            lines.append(QuotaL10n.format("usage.cost_tooltip.claude_code", locale: locale, MetricFormatters.formatCostUsd(summary.claudeEstimatedCostUsd)))
            if sourceFilter == .claude {
                lines.append(QuotaL10n.string("detail.report.tooltip.claude_cache_note", table: "Detail", locale: locale))
            }
        }
        if sourceFilter.includesAgy {
            lines.append(QuotaL10n.format("usage.cost_tooltip.antigravity", locale: locale, MetricFormatters.formatCostUsd(summary.agyEstimatedCostUsd)))
        }
        if let actual = summary.actualSpendUsd, actual >= 0, sourceFilter.includesOcx {
            lines.append(QuotaL10n.format("usage.cost_tooltip.including_actual_deepseek", locale: locale, MetricFormatters.formatCostUsd(actual)))
        }
        if summary.excludedRequests > 0 {
            let excludedCount = MetricFormatters.formatTokensExact(Int64(summary.excludedRequests))
            let key = summary.excludedRequests == 1
                ? "usage.cost_tooltip.excluded_requests.one"
                : "usage.cost_tooltip.excluded_requests.other"
            lines.append(QuotaL10n.format(key, locale: locale, excludedCount))
        }
        if let cost = summary.estimatedCostUsd, cost.isFinite, summary.activeDays > 0 {
            let avg = cost / Double(summary.activeDays)
            let avgDisplay = CostDisplayHelper.isPureActualOverviewSpend(summary) ? MetricFormatters.formatCostUsd(avg) : "~\(MetricFormatters.formatCostUsd(avg))"
            let daysKey = summary.activeDays == 1 ? "usage.summary.days.one" : "usage.summary.days.other"
            let daysLabel = QuotaL10n.format(daysKey, locale: locale, Int64(summary.activeDays))
            lines.append(QuotaL10n.format("usage.tooltip.active_daily_avg", locale: locale, daysLabel, avgDisplay))
        }
        if summary.unpricedTokens > 0 {
            lines.append(QuotaL10n.format("usage.cost_tooltip.unpriced_tokens", locale: locale, MetricFormatters.formatTokensTooltip(summary.unpricedTokens)))
        }
        return lines.joined(separator: "\n")
    }

    private func statsStrip(report: OverviewReport) -> some View {
        let summary = report.summary
        let sourceFilter = report.sourceFilter
        let measuredText = report.requestEvidence == .unavailable
            ? "—"
            : MetricFormatters.formatTokensExact(Int64(summary.measuredRequests))
        let coverageText = summary.requests > 0 ? MetricFormatters.formatPercent(summary.coverageRatio) : "—"
        let coverageTooltip = Self.buildCoverageTooltip(
            valueText: coverageText,
            breakdown: report.coverageBreakdown,
            includesOcx: sourceFilter.includesOcx,
            locale: locale
        )
        let speedText = summary.throughputTokensPerSec.map { String(format: "%.1f", $0) } ?? "—"
        let speedTooltip: String = {
            if summary.timedOutputTokens > 0 && summary.timedDurationMs > 0 {
                let sec = Double(summary.timedDurationMs) / 1000.0
                return QuotaL10n.format(
                    "detail.report.stats.speed_tooltip_detail",
                    table: "Detail",
                    locale: locale,
                    MetricFormatters.formatTokensTooltip(summary.timedOutputTokens),
                    String(format: "%.1f", sec)
                )
            }
            return QuotaL10n.string("detail.report.stats.includes_ttft", table: "Detail", locale: locale)
        }()

        let counts = HStack(spacing: 18) {
            statStripItem(
                labelKey: "detail.report.stats.metered",
                value: measuredText,
                tooltip: report.requestEvidence == .complete ? nil : UsageRequestPresentation(report: report, locale: locale).tooltip
            )
            if report.participatingSources.contains(.ocx), report.requestEvidence != .unavailable {
                statStripItem(
                    labelKey: "detail.report.stats.coverage",
                    value: coverageText,
                    tooltip: report.requestEvidence == .partial
                        ? coverageTooltip + "\n" + QuotaL10n.string("usage.requests.partial_scope", locale: locale)
                        : coverageTooltip
                )
            }
        }
        let performance = HStack(spacing: 18) {
            statStripItem(
                labelKey: "detail.report.stats.cache_write",
                value: MetricFormatters.formatTokens(summary.cacheWriteTokens),
                tooltip: MetricFormatters.formatTokensTooltip(summary.cacheWriteTokens)
            )
            if summary.throughputTokensPerSec != nil {
                statStripItem(
                    labelKey: "detail.report.stats.output_speed",
                    value: speedText,
                    tooltip: speedTooltip
                )
            }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { counts; performance }.fixedSize()
            VStack(alignment: .leading, spacing: 6) { counts; performance }
        }
        .padding(.horizontal, 2)
    }

    private func statStripItem(labelKey: String, value: String, tooltip: String? = nil) -> some View {
        HStack(spacing: 5) {
            Text(verbatim: QuotaL10n.string(labelKey, table: "Detail", locale: locale))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(verbatim: value)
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
    let hideRequests: Bool
    let timeZone: TimeZone
    let reduceTransparency: Bool
    @Binding var activityMode: OverviewActivityMode

    @State private var hoveredActivityDay: OverviewDayPoint?
    @State private var hoveredActivityWeek: PanelWeeklyBucket?
    @State private var chartPlotWidth: CGFloat = 600
    @Environment(\.locale) private var locale

    private func stepSelection(_ distance: Int) {
        if activityMode == .bar, range == .all {
            hoveredActivityWeek = ActivitySelection.adjacent(
                in: chartData.trendData.weeklyBuckets, selected: hoveredActivityWeek?.id, step: distance
            )
        } else {
            hoveredActivityDay = chartData.heatmap.adjacentDay(to: hoveredActivityDay?.date, step: distance)
        }
    }

    private func clearSelection() {
        hoveredActivityWeek = nil
        hoveredActivityDay = nil
    }

    var body: some View {
        let headerSummary: String = {
            if let week = hoveredActivityWeek, activityMode == .bar, range == .all {
                let startYMD = TimestampNormalizer.dayString(from: week.weekStart, timeZone: timeZone)
                let endYMD = TimestampNormalizer.dayString(from: week.weekEnd, timeZone: timeZone)
                let costStr = week.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
                if hideRequests {
                    return QuotaL10n.format("detail.report.activity.week_summary_no_req", table: "Detail", locale: locale, startYMD, endYMD, MetricFormatters.formatTokens(week.totalTokens), costStr)
                }
                let reqKey = week.requests == 1 ? "detail.report.activity.week_summary.one" : "detail.report.activity.week_summary.other"
                return QuotaL10n.format(reqKey, table: "Detail", locale: locale, startYMD, endYMD, MetricFormatters.formatTokens(week.totalTokens), MetricFormatters.formatTokensExact(Int64(week.requests)), costStr)
            }
            if let day = hoveredActivityDay {
                let costStr = day.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
                if hideRequests {
                    return QuotaL10n.format("detail.report.activity.day_summary_no_req", table: "Detail", locale: locale, day.date, MetricFormatters.formatTokens(day.totalTokens), costStr)
                }
                let reqKey = day.requests == 1 ? "detail.report.activity.day_summary.one" : "detail.report.activity.day_summary.other"
                return QuotaL10n.format(reqKey, table: "Detail", locale: locale, day.date, MetricFormatters.formatTokens(day.totalTokens), MetricFormatters.formatTokensExact(Int64(day.requests)), costStr)
            }
            if activityMode == .calendar {
                if chartData.heatmap.isAnchoredToSourceSpan, let span = chartData.heatmap.windowSpan {
                    let startText = DetailFormatting.formatSpanDate(span.start, isUTC: false, locale: locale)
                    let endText = DetailFormatting.formatSpanDate(span.end, isUTC: false, locale: locale)
                    return QuotaL10n.format("detail.report.activity.span_total", table: "Detail", locale: locale, startText, endText, MetricFormatters.formatTokens(chartData.heatmap.visibleTotalTokens))
                }
                let key = range == .all ? "detail.report.activity.last_12m_total" : "detail.report.activity.period_total"
                return QuotaL10n.format(key, table: "Detail", locale: locale, MetricFormatters.formatTokens(chartData.heatmap.visibleTotalTokens))
            }
            return QuotaL10n.format("detail.report.activity.period_total", table: "Detail", locale: locale, MetricFormatters.formatTokens(rangeTotalTokens))
        }()

        let avgLegendLabel: LocalizedStringResource? = {
            guard activityMode == .bar else { return nil }
            switch range {
            case .all: return QuotaL10n.resource("usage.trend.four_week_avg")
            case .thirtyDays: return QuotaL10n.resource("usage.trend.seven_day_avg")
            case .sevenDays, .today: return nil
            }
        }()

        DetailCard(reduceTransparency: reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("detail.report.activity.title", tableName: "Detail", bundle: .module)
                        .font(.system(size: 14, weight: .semibold))

                    Text(verbatim: headerSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 8)

                    Picker(selection: $activityMode) {
                        ForEach(OverviewActivityMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    } label: {
                        Text("usage.trend.picker_label", bundle: .module)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }

                if activityMode == .bar {
                    HStack {
                        Spacer(minLength: 0)
                        trendLegend(for: chartData.trendData, avgLabel: avgLegendLabel)
                    }
                }

                Group {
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
                .modifier(ActivityInspection(
                    value: headerSummary,
                    hasSelection: hoveredActivityDay != nil || hoveredActivityWeek != nil,
                    step: stepSelection,
                    clear: clearSelection
                ))
            }
        }
        .onChange(of: range) { _, _ in
            clearSelection()
        }
        .onChange(of: sourceFilter) { _, _ in
            clearSelection()
        }
        .onChange(of: activityMode) { _, _ in
            clearSelection()
        }
    }

    private func trendLegend(for trend: PanelUsageVisualData, avgLabel: LocalizedStringResource?) -> some View {
        let families = trend.displayedFamilies
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                legendItems(families, average: avgLabel)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8, alignment: .leading)], spacing: 6) {
                legendItems(families, average: avgLabel)
            }
        }
    }

    @ViewBuilder
    private func legendItems(_ families: [ModelFamily], average avgLabel: LocalizedStringResource?) -> some View {
        ForEach(families, id: \.self) { family in
            HStack(spacing: 4) {
                ModelBrandMark(family, size: 13)
                Capsule().fill(family.color).frame(width: 3, height: 10)
                Text(verbatim: family.displayName(locale: locale))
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

    @ViewBuilder
    private func weeklyBarChart(trend: PanelUsageVisualData, hideRequests: Bool) -> some View {
        let chartHeight: CGFloat = 178
        if trend.weeklyBarPoints.isEmpty {
            Text("detail.report.activity.empty", tableName: "Detail", bundle: .module)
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
            let weekAxisLabel = QuotaL10n.string("usage.chart.axis.week", locale: locale)
            let familyAxisLabel = QuotaL10n.string("usage.chart.axis.family", locale: locale)
            let avgAxisLabel = QuotaL10n.string("usage.trend.four_week_avg", locale: locale)

            let baseChart = Chart {
                ForEach(trend.weeklyBarPoints) { point in
                    BarMark(
                        x: .value(weekAxisLabel, point.weekCenter),
                        y: .value("Token", Double(point.tokens)),
                        width: .fixed(barWidth)
                    )
                    .foregroundStyle(by: .value(familyAxisLabel, point.family.displayName(locale: locale)))
                }

                ForEach(trend.fourWeekAveragePoints) { avg in
                    LineMark(
                        x: .value(weekAxisLabel, avg.date),
                        y: .value(avgAxisLabel, avg.averageTokens)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.primary.opacity(0.85))
                }

                if let last = trend.fourWeekAveragePoints.last {
                    PointMark(
                        x: .value(weekAxisLabel, last.date),
                        y: .value(avgAxisLabel, last.averageTokens)
                    )
                    .symbolSize(16)
                    .foregroundStyle(Color.primary.opacity(0.85))
                }

                ForEach(barLabels) { label in
                    PointMark(
                        x: .value(weekAxisLabel, label.date),
                        y: .value("Token", label.yAnchor)
                    )
                    .opacity(0)
                    .annotation(position: .top, alignment: .center, spacing: 2) {
                        Text(verbatim: MetricFormatters.formatTokens(label.totalTokens))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .chartForegroundStyleScale(
                domain: ModelFamily.allCases.map { $0.displayName(locale: locale) },
                range: ModelFamily.allCases.map(ModelFamilyStyle.color(for:))
            )
            .chartLegend(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel {
                        if let num = value.as(Double.self) {
                            Text(verbatim: MetricFormatters.formatTokens(fromDouble: num))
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
                            Text(verbatim: DateParsingHelper.formatLocalMonthDay(date, timeZone: timeZone, locale: locale))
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
            Text("detail.report.activity.empty", tableName: "Detail", bundle: .module)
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
            let dateAxisLabel = QuotaL10n.string("usage.chart.axis.date", locale: locale)
            let familyAxisLabel = QuotaL10n.string("usage.chart.axis.family", locale: locale)
            let avgAxisLabel = QuotaL10n.string("usage.trend.seven_day_avg", locale: locale)

            let baseChart = Chart {
                ForEach(trend.dailyBarPoints) { point in
                    BarMark(
                        x: .value(dateAxisLabel, point.date, unit: .day),
                        y: .value("Token", Double(point.tokens))
                    )
                    .foregroundStyle(by: .value(familyAxisLabel, point.family.displayName(locale: locale)))
                }

                if !avgPoints.isEmpty {
                    ForEach(avgPoints) { avg in
                        LineMark(
                            x: .value(dateAxisLabel, avg.date, unit: .day),
                            y: .value(avgAxisLabel, avg.averageTokens)
                        )
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Color.primary.opacity(0.85))
                    }

                    if let last = avgPoints.last {
                        PointMark(
                            x: .value(dateAxisLabel, last.date, unit: .day),
                            y: .value(avgAxisLabel, last.averageTokens)
                        )
                        .symbolSize(16)
                        .foregroundStyle(Color.primary.opacity(0.85))
                    }
                }

                ForEach(barLabels) { label in
                    PointMark(
                        x: .value(dateAxisLabel, label.date, unit: .day),
                        y: .value("Token", label.yAnchor)
                    )
                    .opacity(0)
                    .annotation(position: .top, alignment: .center, spacing: 2) {
                        Text(verbatim: MetricFormatters.formatTokens(label.totalTokens))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .chartForegroundStyleScale(
                domain: ModelFamily.allCases.map { $0.displayName(locale: locale) },
                range: ModelFamily.allCases.map(ModelFamilyStyle.color(for:))
            )
            .chartLegend(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel {
                        if let num = value.as(Double.self) {
                            Text(verbatim: MetricFormatters.formatTokens(fromDouble: num))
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
                            Text(verbatim: DateParsingHelper.formatLocalMonthDay(date, timeZone: timeZone, locale: locale))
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
            return QuotaL10n.format("detail.report.heatmap.tooltip_no_requests", table: "Detail", locale: locale, day.date, tokText, costText)
        }
        let reqText = MetricFormatters.formatTokensExact(Int64(day.requests))
        return QuotaL10n.format("detail.report.heatmap.tooltip", table: "Detail", locale: locale, day.date, tokText, reqText, costText)
    }

    private func weekHoveredTooltip(hideRequests: Bool) -> String {
        guard let week = hoveredActivityWeek else { return "" }
        let startYMD = TimestampNormalizer.dayString(from: week.weekStart, timeZone: timeZone)
        let endYMD = TimestampNormalizer.dayString(from: week.weekEnd, timeZone: timeZone)
        let spanTitle = "\(startYMD) – \(endYMD)"
        let tokText = MetricFormatters.formatTokensTooltip(week.totalTokens)
        let costText = week.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
        if hideRequests {
            return QuotaL10n.format("detail.report.heatmap.tooltip_no_requests", table: "Detail", locale: locale, spanTitle, tokText, costText)
        }
        let reqText = MetricFormatters.formatTokensExact(Int64(week.requests))
        return QuotaL10n.format("detail.report.heatmap.tooltip", table: "Detail", locale: locale, spanTitle, tokText, reqText, costText)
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
    let families: [FamilyUsage]
    let showAllTabs: Bool
    let hideEmptyColumns: Bool
    let reduceTransparency: Bool
    @Binding var breakdownTab: OverviewBreakdownTab
    @Binding var searchText: String

    @State private var expandedModelIDs: Set<String> = []
    @Binding var familyFilter: ModelFamily?
    @State private var collapsedSingleSearchIDs: Set<String> = []
    @State private var showsAllItems = false
    @State private var tableWidth: CGFloat = 0
    @State private var inspectedID: String?
    @Environment(\.locale) private var locale

    @State private var modelSortOrder = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]
    @State private var providerSortOrder = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]
    @State private var accountSortOrder = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]
    @State private var appSortOrder = [KeyPathComparator(\OverviewTableItem.totalTokens, order: .reverse)]

    var body: some View {
        let tabs = (showAllTabs ? OverviewBreakdownTab.allCases : [.models, .families])
            .filter { rowCount(for: $0) > 0 }
        let activeTab = tabs.contains(breakdownTab) ? breakdownTab : (tabs.first ?? .models)
        let selection = familyFilter.flatMap { filter in
            FamilyUsageDistribution(families).ranked.first { $0.usage.family == filter }
        }
        let family = selection?.usage.family

        DetailCard(reduceTransparency: reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    if tabs.count > 1 {
                        Picker(selection: Binding(get: { activeTab }, set: { breakdownTab = $0 })) {
                            ForEach(tabs) { tab in
                                Text(tab.localizedTitle).tag(tab)
                            }
                        } label: {
                            Text("detail.report.breakdown.picker_label", tableName: "Detail", bundle: .module)
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .fixedSize()
                    } else {
                        Text(activeTab.localizedTitle)
                            .font(.system(size: 14, weight: .semibold))
                    }

                    Spacer()

                    if activeTab != .families, rowCount(for: activeTab) > 1 || !searchText.isEmpty {
                        searchField
                    }
                }

                switch activeTab {
                case .models:
                    if let family, let selection {
                        Button { familyFilter = nil } label: {
                            HStack(spacing: 5) {
                                ModelBrandMark(family, size: 15)
                                Text(verbatim: family.displayName(locale: locale))
                                Text(verbatim: "\(MetricFormatters.formatTokens(selection.usage.tokens)) · \(selection.percentage)")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.bordered)
                        .help(Text("usage.models.all", bundle: .module))
                        .accessibilityHint(Text("usage.models.all", bundle: .module))
                    }
                    breakdownTable(
                        tabKey: activeTab.rawValue,
                        rows: report.models.filter { family == nil || ($0.family ?? .other) == family },
                        sortOrder: $modelSortOrder,
                        showLogos: false,
                        useDisclosure: true,
                        emptyMessage: QuotaL10n.string("detail.report.breakdown.empty.models", table: "Detail", locale: locale)
                    )
                case .families:
                    FamilyUsageBreakdown(totals: families) { item in
                        familyFilter = item.family
                        searchText = ""
                        breakdownTab = .models
                    }
                case .providers:
                    breakdownTable(
                        tabKey: activeTab.rawValue,
                        rows: report.providers,
                        sortOrder: $providerSortOrder,
                        showLogos: true,
                        useDisclosure: false,
                        emptyMessage: QuotaL10n.string("detail.report.breakdown.empty.providers", table: "Detail", locale: locale)
                    )
                case .accounts:
                    breakdownTable(
                        tabKey: activeTab.rawValue,
                        rows: report.accounts,
                        sortOrder: $accountSortOrder,
                        showLogos: false,
                        useDisclosure: false,
                        emptyMessage: (report.sourceFilter == .ocx || report.sourceFilter == .all)
                            ? QuotaL10n.string("detail.report.breakdown.empty.accounts", table: "Detail", locale: locale)
                            : QuotaL10n.format("detail.report.breakdown.empty.no_accounts_dimension", table: "Detail", locale: locale, report.sourceFilter.displayTitle(locale: locale))
                    )
                case .apps:
                    breakdownTable(
                        tabKey: activeTab.rawValue,
                        rows: report.apps,
                        sortOrder: $appSortOrder,
                        showLogos: true,
                        useDisclosure: false,
                        emptyMessage: QuotaL10n.string("detail.report.breakdown.empty.apps", table: "Detail", locale: locale)
                    )
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tableWidth = $0 - 28 }
        .onChange(of: searchText) { _, _ in
            collapsedSingleSearchIDs.removeAll()
            showsAllItems = false
        }
        .onChange(of: familyFilter) { _, _ in showsAllItems = false }
        .onChange(of: breakdownTab) { _, tab in
            if tab != .models { familyFilter = nil }
            searchText = ""
            showsAllItems = false
        }
        .onChange(of: report.range) { _, _ in familyFilter = nil }
        .onChange(of: report.sourceFilter) { _, _ in familyFilter = nil }
    }

    private func rowCount(for tab: OverviewBreakdownTab) -> Int {
        switch tab {
        case .models: report.models.count
        case .families: families.count
        case .providers: report.providers.count
        case .accounts: report.accounts.count
        case .apps: report.apps.count
        }
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(text: $searchText, prompt: Text("detail.report.breakdown.search_prompt", tableName: "Detail", bundle: .module)) {
                Text("detail.report.breakdown.search_prompt", tableName: "Detail", bundle: .module)
            }
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .frame(minWidth: 70, maxWidth: 155)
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
        let available = BreakdownColumnVisibility.resolve(
            report: report,
            rows: rows,
            hideEmptyColumns: hideEmptyColumns
        )
        let columnVisibility = available.fitting(width: tableWidth)
        let items = rows
            .map { OverviewTableItem.make(from: $0, sortOrder: currentSort, locale: locale) }
            .filter { item in
                guard !query.isEmpty else { return true }
                return item.matchesSelf(query: query) || !item.matchingChildren(query: query).isEmpty
            }
            .sorted(using: currentSort)

        if items.isEmpty {
            Text(verbatim: rows.isEmpty ? emptyMessage : QuotaL10n.string("detail.report.breakdown.no_matches", table: "Detail", locale: locale))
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
                    TableColumn(QuotaL10n.string("detail.report.table.col.name", table: "Detail", locale: locale), value: \.displayName) { row in
                        HStack(spacing: 4) {
                            breakdownNameCell(row: row, showLogos: showLogos, query: query)
                            if columnVisibility != available {
                                extraMetricsButton(row, columns: available)
                            }
                        }
                        .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                    }
                    .width(min: 145, ideal: tableWidth >= 540 ? 235 : 170, max: .infinity)

                    TableColumn(QuotaL10n.string(familyFilter == nil ? "detail.report.table.col.share" : "detail.report.table.col.of_total", table: "Detail", locale: locale), value: \.shareRatio) { row in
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

                            Text(verbatim: MetricFormatters.formatPercent(row.shareRatio))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(width: 32, alignment: .trailing)
                        }
                        .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                    }
                    .width(min: 58, ideal: 64, max: 80)

                    TableColumn(QuotaL10n.string("detail.report.table.col.tokens", table: "Detail", locale: locale), value: \.totalTokens) { row in
                        Text(verbatim: MetricFormatters.formatTokens(row.totalTokens))
                            .monospacedDigit()
                            .lineLimit(1)
                            .hoverCard(MetricFormatters.formatTokensTooltip(row.totalTokens))
                            .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                    }
                    .width(min: 68, ideal: 70, max: 80)

                    TableColumn(QuotaL10n.string("detail.report.table.col.api_estimate", table: "Detail", locale: locale), value: \.sortableCost) { row in
                        Text(verbatim: CostDisplayHelper.modelCostLabel(
                            totalCost: row.estimatedCostUsd,
                            actualSpend: row.actualSpendUsd,
                            supplementedCost: row.supplementedCostUsd,
                            locale: locale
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
                            excludedRequests: row.excludedRequests,
                            locale: locale
                        ))
                    }
                    .width(min: 82, ideal: 86, max: 104)

                    if columnVisibility.showRequests {
                        TableColumn(QuotaL10n.string("detail.report.table.col.requests", table: "Detail", locale: locale), value: \.requests) { row in
                            Text(verbatim: formatRequestCellValue(count: row.requests, row: row))
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                        }
                        .width(min: 56, ideal: 58, max: 72)
                    }

                    if columnVisibility.showMeasuredRequests {
                        TableColumn(QuotaL10n.string("detail.report.table.col.metered", table: "Detail", locale: locale), value: \.measuredRequests) { row in
                            Text(verbatim: formatRequestCellValue(count: row.measuredRequests, row: row))
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                        }
                        .width(min: 52, ideal: 56, max: 68)
                    }

                    if columnVisibility.showThroughput {
                        TableColumn(QuotaL10n.string("detail.report.table.col.output_speed", table: "Detail", locale: locale), value: \.sortableThroughput) { row in
                            Text(verbatim: row.throughputTokensPerSec.map { String(format: "%.1f tok/s", $0) } ?? "—")
                                .monospacedDigit()
                                .lineLimit(1)
                                .hoverCard(QuotaL10n.string("detail.report.stats.includes_ttft", table: "Detail", locale: locale))
                                .frame(height: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                        }
                        .width(min: 72, ideal: 76, max: 92)
                    }

                    if columnVisibility.showCacheHitRate {
                        TableColumn(QuotaL10n.string("detail.report.table.col.hit_rate", table: "Detail", locale: locale), value: \.cacheHitRate, comparator: NilLastOptionalDoubleComparator()) { row in
                            Text(verbatim: MetricFormatters.formatPercent(row.cacheHitRate))
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: BreakdownTableMetrics.singleLineCellHeight, maxHeight: BreakdownTableMetrics.singleLineCellHeight, alignment: .leading)
                                .contentShape(Rectangle())
                                .hoverCard(Self.cacheHitRateTooltip(for: row, locale: locale))
                        }
                        .width(min: 54, ideal: 56, max: 70)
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
                .id("\(tabKey)-\(locale.identifier)-\(columnVisibility.showRequests)-\(columnVisibility.showMeasuredRequests)-\(columnVisibility.showThroughput)-\(columnVisibility.showCacheHitRate)")
                .frame(height: tableHeight)
                .scrollDisabled(true)

                if items.count > BreakdownTableMetrics.collapsedItemLimit {
                    Button {
                        showsAllItems.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            if showsAllItems {
                                Text("detail.common.collapse", tableName: "Detail", bundle: .module)
                            } else {
                                Text(QuotaL10n.resource("detail.report.breakdown.show_all_items", defaultValue: "Show All \(Int64(items.count)) Items", table: "Detail"))
                            }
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

    private func formatRequestCellValue(count: Int, row: OverviewTableItem) -> String {
        guard row.requestEvidence != .unavailable else { return "—" }
        let value = MetricFormatters.formatTokensExact(Int64(count))
        return row.requestEvidence == .partial ? "≥" + value : value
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
                if let service = row.service { QuotaServiceMark(service, size: 13) }
                Text(row.displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                if showLogos, let service = row.service {
                    QuotaServiceMark(service, size: 15)
                } else if showLogos, let logo = SourceLogo.from(logoKey: row.logoKey) {
                    SourceLogoView(logo: logo, size: 15)
                } else if let family = row.family {
                    ModelBrandMark(family, size: 15)
                }

                Text(row.displayName)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)

                if row.children.count > 1, tableWidth >= 545 {
                    Text(verbatim: AppLocalization.string(
                        QuotaL10n.resource("usage.models.source_count", defaultValue: "\(Int64(row.children.count)) sources"),
                        locale: locale
                    ))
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
                    Text(verbatim: matchedSingle.displayName)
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: row.displayName))
        .hoverCard(breakdownNameTooltip(for: row))
    }

    private func extraMetricsButton(_ row: OverviewTableItem, columns: BreakdownColumnVisibility) -> some View {
        Button {
            inspectedID = row.id
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(QuotaL10n.resource("detail.report.metrics_for", defaultValue: "Metrics for \(row.displayName)", table: "Detail")))
        .popover(isPresented: Binding(
            get: { inspectedID == row.id },
            set: { if !$0 && inspectedID == row.id { inspectedID = nil } }
        )) {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: row.displayName).font(.headline)
                if columns.showRequests {
                    LabeledContent {
                        Text(verbatim: formatRequestCellValue(count: row.requests, row: row))
                    } label: {
                        Text("detail.report.table.col.requests", tableName: "Detail", bundle: .module)
                    }
                }
                if columns.showMeasuredRequests {
                    LabeledContent {
                        Text(verbatim: formatRequestCellValue(count: row.measuredRequests, row: row))
                    } label: {
                        Text("detail.report.table.col.metered", tableName: "Detail", bundle: .module)
                    }
                }
                if columns.showCacheHitRate {
                    LabeledContent {
                        Text(verbatim: MetricFormatters.formatPercent(row.cacheHitRate))
                    } label: {
                        Text("detail.report.table.col.hit_rate", tableName: "Detail", bundle: .module)
                    }
                }
                if columns.showThroughput {
                    LabeledContent {
                        Text(verbatim: row.throughputTokensPerSec.map { String(format: "%.1f tok/s", $0) } ?? "—")
                    } label: {
                        Text("detail.report.table.col.output_speed", tableName: "Detail", bundle: .module)
                    }
                }
            }
            .monospacedDigit()
            .frame(width: 228)
            .padding()
        }
    }

    private func breakdownNameTooltip(for row: OverviewTableItem) -> String {
        var lines: [String] = [row.displayName]
        if let subtitle = row.subtitle, !subtitle.isEmpty, subtitle != row.displayName {
            lines.append(QuotaL10n.format("detail.report.breakdown.tooltip.identifier", table: "Detail", locale: locale, subtitle))
        }
        if row.isAmbiguous {
            lines.append(QuotaL10n.string("detail.report.breakdown.tooltip.ambiguous", table: "Detail", locale: locale))
        }
        if row.requestEvidence == .partial {
            lines.append(QuotaL10n.format("usage.requests.known_count", locale: locale, MetricFormatters.formatTokensExact(Int64(row.requests))))
            lines.append(QuotaL10n.format("usage.tooltip.total_tokens", locale: locale, MetricFormatters.formatTokensTooltip(row.totalTokens)))
        } else if row.requestEvidence == .unavailable {
            lines.append(QuotaL10n.format("detail.report.breakdown.tooltip.tokens_only", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(row.totalTokens)))
        } else {
            let key = row.requests == 1 ? "detail.report.breakdown.tooltip.req_tokens.one" : "detail.report.breakdown.tooltip.req_tokens.other"
            lines.append(QuotaL10n.format(key, table: "Detail", locale: locale, MetricFormatters.formatTokensExact(Int64(row.requests)), MetricFormatters.formatTokensTooltip(row.totalTokens)))
        }
        if !row.isChild && !row.children.isEmpty {
            lines.append(QuotaL10n.string("detail.report.breakdown.tooltip.sources_header", table: "Detail", locale: locale))
            for src in row.children {
                if src.requests == 0 && src.totalTokens > 0 {
                    lines.append("• " + QuotaL10n.format("detail.report.breakdown.tooltip.src_tokens", table: "Detail", locale: locale, src.displayName, MetricFormatters.formatTokensTooltip(src.totalTokens)))
                } else {
                    let key = src.requests == 1 ? "detail.report.breakdown.tooltip.src_req_tokens.one" : "detail.report.breakdown.tooltip.src_req_tokens.other"
                    lines.append("• " + QuotaL10n.format(key, table: "Detail", locale: locale, src.displayName, MetricFormatters.formatTokensExact(Int64(src.requests)), MetricFormatters.formatTokensTooltip(src.totalTokens)))
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func cacheHitRateTooltip(for row: OverviewTableItem, locale: Locale) -> String {
        if row.cacheObservedInputTokens == nil && row.cacheReadTokens == 0 && row.cacheWriteTokens == 0 {
            return [
                QuotaL10n.format("detail.report.breakdown.tooltip.cache_read", table: "Detail", locale: locale, "—"),
                QuotaL10n.format("usage.tooltip.cache_write", locale: locale, "—"),
                QuotaL10n.format("detail.report.breakdown.tooltip.observed_input", table: "Detail", locale: locale, "—")
            ].joined(separator: "\n")
        }
        let observedText = row.cacheObservedInputTokens
            .flatMap { $0 > 0 ? MetricFormatters.formatTokensTooltip($0) : nil }
            ?? "—"
        return [
            QuotaL10n.format("detail.report.breakdown.tooltip.cache_read", table: "Detail", locale: locale, MetricFormatters.formatTokensTooltip(row.cacheReadTokens)),
            QuotaL10n.format("usage.tooltip.cache_write", locale: locale, MetricFormatters.formatTokensTooltip(row.cacheWriteTokens)),
            QuotaL10n.format("detail.report.breakdown.tooltip.observed_input", table: "Detail", locale: locale, observedText)
        ].joined(separator: "\n")
    }
}

private struct OverviewTableItem: Identifiable {
    let id: String
    let displayName: String
    let subtitle: String?
    let family: ModelFamily?
    let service: QuotaService?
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
    let requestEvidence: RequestEvidence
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
        sortOrder: [KeyPathComparator<OverviewTableItem>],
        locale: Locale
    ) -> OverviewTableItem {
        let childItems = row.sources.map { src in
            OverviewTableItem(
                id: src.id,
                displayName: QuotaL10n.sanitizeDisplay(src.localizedDisplayName(locale: locale), locale: locale),
                subtitle: nil,
                family: row.family,
                service: QuotaService.resolve(src.providerKey),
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
                requestEvidence: src.requests == 0 && src.totalTokens > 0 ? .unavailable : .complete,
                measuredRequests: src.measuredRequests,
                throughputTokensPerSec: src.throughputTokensPerSec,
                isChild: true,
                children: []
            )
        }
        .sorted(using: sortOrder)

        return OverviewTableItem(
            id: row.id,
            displayName: QuotaL10n.sanitizeDisplay(row.localizedDisplayName(locale: locale), locale: locale),
            subtitle: row.localizedSubtitle(locale: locale).map { QuotaL10n.sanitizeDisplay($0, locale: locale) },
            family: row.family,
            service: row.id.hasPrefix("provider:") ? QuotaService.resolve(row.key) : nil,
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
            requestEvidence: row.requestEvidence,
            measuredRequests: row.measuredRequests,
            throughputTokensPerSec: row.throughputTokensPerSec,
            isChild: false,
            children: childItems
        )
    }
}
