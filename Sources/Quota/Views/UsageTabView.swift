import Charts
import QuotaCore
import QuotaDesign
import SwiftUI

private enum AllTrendMode: String, CaseIterable, Identifiable {
    case calendar
    case bar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calendar: return "日历"
        case .bar: return "柱状"
        }
    }
}

struct UsageTabView: View {
    let store: AppStore

    private let selectableRanges: [UsageRange] = [.today, .sevenDays, .thirtyDays, .all]

    @State private var allTrendMode: AllTrendMode = .calendar
    @State private var isRemainingModelsExpanded = false
    @State private var hoveredHeatmapDay: OverviewDayPoint?

    var body: some View {
        let range = store.selectedUsageRange
        let ocxState = store.snapshot.usageState(for: range)
        let agyState = store.snapshot.agyTokenHistory
        let targetKey = store.panelOverviewCacheKey(for: range)
        let entry = store.panelOverviewEntry(for: range, expectedKey: targetKey)
        let activeReport: OverviewReport? = {
            guard let report = entry?.report, !report.participatingSources.isEmpty else {
                return nil
            }
            return report
        }()

        VStack(alignment: .leading, spacing: PanelMetrics.groupSpacing) {
            rangePicker

            statusBanners(
                range: range,
                ocxState: ocxState,
                agyState: agyState,
                report: activeReport
            )

            if let entry, let report = activeReport {
                summaryCards(report: report, range: range)

                switch range {
                case .today:
                    todayProportionCard(report: report)
                case .sevenDays:
                    dailyTrendCard(visual: entry.visualData, range: .sevenDays)
                case .thirtyDays:
                    dailyTrendCard(visual: entry.visualData, range: .thirtyDays)
                case .all:
                    allTrendCard(visual: entry.visualData)
                }

                topModelsCard(report: report)
            } else {
                emptyOrLoadingCard(
                    ocxState: ocxState,
                    agyState: agyState,
                    range: range,
                    isComputing: store.isComputingPanelOverview(for: range, expectedKey: targetKey)
                )
            }
        }
        .onAppear {
            store.ensurePanelOverviewCurrent(for: range)
        }
        .onChange(of: targetKey) { _, _ in
            store.ensurePanelOverviewCurrent(for: range)
        }
        .onChange(of: range) { _, _ in
            isRemainingModelsExpanded = false
            hoveredHeatmapDay = nil
        }
        .onChange(of: store.isPanelVisible) { _, isVisible in
            if !isVisible {
                isRemainingModelsExpanded = false
                hoveredHeatmapDay = nil
            }
        }
    }

    private var rangePicker: some View {
        HStack(spacing: 4) {
            ForEach(selectableRanges, id: \.self) { range in
                let isSelected = store.selectedUsageRange == range
                Button {
                    store.selectUsageRange(range)
                } label: {
                    Text(range.displayTitle)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSelected ? Color.primary.opacity(0.11) : Color.clear)
                        )
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(range.displayTitle)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(PanelMetrics.cardFillOpacity(reduceTransparency: store.reduceTransparency)))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private func statusBanners(
        range: UsageRange,
        ocxState: SourceFetchState<UsageReport>,
        agyState: SourceFetchState<AgyTokenHistorySummary>,
        report: OverviewReport?
    ) -> some View {
        let availability = store.snapshot.sourceAvailability

        if availability.isActive(.ocx), let err = ocxState.lastError {
            if let fetchedAt = ocxState.fetchedAt, ocxState.value != nil {
                let age = MetricFormatters.formatRelativeAge(since: fetchedAt)
                SourceInlineBanner(
                    message: "ocx \(err.shortDescription(locale: store.locale)) · \(age)",
                    isWarning: true,
                    reduceTransparency: store.reduceTransparency,
                    onRetry: { store.retrySource(.ocxUsage(range, .all)) }
                )
            } else if report != nil {
                SourceInlineBanner(
                    message: "ocx \(err.shortDescription(locale: store.locale))",
                    isWarning: true,
                    reduceTransparency: store.reduceTransparency,
                    onRetry: { store.retrySource(.ocxUsage(range, .all)) }
                )
            }
        } else if availability.isActive(.ocx),
                  let report,
                  !report.participatingSources.contains(.ocx),
                  let fetchedAt = ocxState.fetchedAt,
                  ocxState.value != nil,
                  !isSameLocalDay(fetchedAt, as: Date()) {
            SourceInlineBanner(
                message: "ocx \(DateParsingHelper.formatMonthDay(fetchedAt))",
                isWarning: false,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.ocxUsage(range, .all)) }
            )
        }

        if availability.isActive(.agy), let agyErr = agyState.lastError, agyErr != .fileMissing, report != nil {
            SourceInlineBanner(
                message: agyBannerMessage(error: agyErr, agyState: agyState),
                isWarning: true,
                reduceTransparency: store.reduceTransparency,
                onRetry: { store.retrySource(.agyTokenHistory) }
            )
        }

        if range == .all, report != nil {
            if availability.isActive(.codex), let codexErr = store.snapshot.codexTokenHistory.lastError, codexErr != .fileMissing {
                SourceInlineBanner(
                    message: "Codex \(codexErr.shortDescription(locale: store.locale))",
                    isWarning: true,
                    reduceTransparency: store.reduceTransparency,
                    onRetry: { store.retrySource(.codexTokenHistory) }
                )
            }
            if availability.isActive(.claude), let claudeErr = store.snapshot.claudeHistory.lastError, claudeErr != .fileMissing {
                SourceInlineBanner(
                    message: "Claude Code \(claudeErr.shortDescription(locale: store.locale))",
                    isWarning: true,
                    reduceTransparency: store.reduceTransparency,
                    onRetry: { store.retrySource(.claudeHistory) }
                )
            }
        }
    }

    private func isSameLocalDay(_ date: Date, as reference: Date) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = store.currentTimeZone()
        return cal.isDate(date, inSameDayAs: reference)
    }

    private func agyBannerMessage(error: SourceError, agyState: SourceFetchState<AgyTokenHistorySummary>) -> String {
        var details: [String] = ["agy \(error.shortDescription(locale: store.locale))"]
        if let agyVal = agyState.value {
            if agyVal.reusedOnErrorDatabaseCount > 0 {
                details.append("复用旧缓存 \(agyVal.reusedOnErrorDatabaseCount) 库")
            }
            if agyVal.skippedStepRows > 0 {
                details.append("跳行 \(agyVal.skippedStepRows)")
            }
        }
        if !error.isPartialRead, let fetchedAt = agyState.fetchedAt, agyState.value != nil {
            details.append("显示\(MetricFormatters.formatRelativeAge(since: fetchedAt))缓存")
        }
        return details.joined(separator: " · ")
    }

    private func summaryCards(report: OverviewReport, range: UsageRange) -> some View {
        let s = report.summary
        let hasOcx = report.participatingSources.contains(.ocx) || !report.accounts.isEmpty
        let hasAgy = report.participatingSources.contains(.agy)

        let cacheHitRate = s.cacheHitRate

        let reqTooltip = [
            "总请求：\(MetricFormatters.formatTokensExact(Int64(s.requests)))",
            "已计量：\(MetricFormatters.formatTokensExact(Int64(s.measuredRequests)))",
            "活跃天数：\(s.activeDays) 天"
        ].joined(separator: "\n")

        var tokTooltipLines = [
            "总计：\(MetricFormatters.formatTokensTooltip(s.totalTokens))",
            "输入：\(MetricFormatters.formatTokensTooltip(s.inputTokens))"
        ]
        if let observedInput = s.cacheObservedInputTokens, observedInput > 0 {
            tokTooltipLines.append("已观测输入：\(MetricFormatters.formatTokensTooltip(observedInput))")
        }
        tokTooltipLines.append("输出：\(MetricFormatters.formatTokensTooltip(s.outputTokens))")
        tokTooltipLines.append("缓存读取：\(MetricFormatters.formatTokensTooltip(s.cacheReadTokens))")
        if s.cacheWriteTokens > 0 {
            tokTooltipLines.append("缓存写入：\(MetricFormatters.formatTokensTooltip(s.cacheWriteTokens))")
        }
        if let cacheHitRate {
            tokTooltipLines.append("缓存命中率：\(MetricFormatters.formatPercent(cacheHitRate))")
        }
        let tokenTooltip = tokTooltipLines.joined(separator: "\n")

        let isPureActual = CostDisplayHelper.isPureActualOverviewSpend(s)
        let costValueText = CostDisplayHelper.panelSummaryCostText(s)
        var costTooltip = CostDisplayHelper.overviewSummaryTooltip(
            summary: s,
            includesOcx: hasOcx,
            includesAgy: hasAgy
        )
        if let cost = s.estimatedCostUsd, cost.isFinite, s.activeDays > 0 {
            let avg = cost / Double(s.activeDays)
            let prefix = isPureActual ? "" : "~"
            costTooltip += "\n活跃日均（\(s.activeDays) 天）：\(prefix)\(MetricFormatters.formatCostUsd(avg))"
        }

        return TonalCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: QuotaStyle.small) {
                HStack(alignment: .firstTextBaseline) {
                    Text(MetricFormatters.formatTokens(s.totalTokens))
                        .font(QuotaStyle.number(.largeTitle))
                    Text("Token").font(.headline).foregroundStyle(.secondary)
                    Spacer()
                    if range != .today {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(s.activeDays) 天活跃")
                            if s.activeDays > 0, let cost = s.estimatedCostUsd, cost.isFinite {
                                let value = MetricFormatters.formatCostUsd(cost / Double(s.activeDays))
                                Text(isPureActual ? "日均 \(value)" : "日均 ~\(value)")
                            }
                        }
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .hoverCard(tokenTooltip)
                HairlineDivider()
                HStack(spacing: QuotaStyle.small) {
                    metricCard(title: "请求", value: MetricFormatters.formatTokens(Int64(s.requests)), tooltip: reqTooltip)
                    metricCard(title: isPureActual ? "实付" : "API 估算", value: costValueText, tooltip: costTooltip)
                    metricCard(title: "缓存命中", value: MetricFormatters.formatPercent(cacheHitRate), tooltip: tokenTooltip)
                }
            }
        }
    }

    private func metricCard(title: String, value: String, tooltip: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value)
                .font(QuotaStyle.number(.title3))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .hoverCard(tooltip)
    }

    @ViewBuilder
    private func todayProportionCard(report: OverviewReport) -> some View {
        let classified = report.models.filter { !$0.isUnclassified }
        let top5 = Array(classified.prefix(5))
        let total = max(Int64(1), report.summary.totalTokens)

        TonalCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                Text("模型占比（今日）")
                    .font(.system(size: 13, weight: .semibold))

                if top5.isEmpty {
                    Text("今日暂无模型用量")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(top5) { model in
                        let share = Double(model.totalTokens) / Double(total)
                        let family = model.family ?? .other
                        HStack(spacing: 8) {
                            Text(TextSanitizer.sanitize(model.localizedDisplayName(locale: store.locale)))
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .frame(width: 118, alignment: .leading)

                            GeometryReader { proxy in
                                let width = max(0, proxy.size.width)
                                let barW = model.totalTokens > 0 ? max(4, width * min(max(share, 0), 1)) : 0
                                ZStack(alignment: .leading) {
                                    Capsule(style: .continuous)
                                        .fill(Color.primary.opacity(PanelMetrics.trackFillOpacity(reduceTransparency: store.reduceTransparency)))
                                        .frame(height: 6)
                                    if barW > 0 {
                                        Capsule(style: .continuous)
                                            .fill(ModelFamilyStyle.color(for: family))
                                            .frame(width: min(width, barW), height: 6)
                                    }
                                }
                                .frame(maxHeight: .infinity)
                            }
                            .frame(height: 10)

                            Text(MetricFormatters.formatPercent(share))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .frame(width: 34, alignment: .trailing)
                        }
                        .hoverCard(id: model.id) { PanelModelCardView(model: model) }
                        .accessibilityValue(modelSourceTooltip(model))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dailyTrendCard(visual: PanelUsageVisualData, range: UsageRange) -> some View {
        let points = visual.dailyBarPoints
        let avgPoints = (range == .thirtyDays) ? visual.sevenDayAveragePoints : []

        TonalCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("每日趋势")
                        .font(.system(size: 13, weight: .semibold))
                        .fixedSize()
                    Spacer(minLength: 4)
                    trendLegend(avgLabel: range == .thirtyDays ? "7 日均值" : nil)
                }

                if points.isEmpty {
                    Text("该范围暂无日统计")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(height: 90, alignment: .center)
                } else {
                    dailyBarAndAverageChart(
                        visual: visual,
                        avgPoints: avgPoints,
                        desiredXMarks: range == .sevenDays ? 7 : 5
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func dailyBarAndAverageChart(
        visual: PanelUsageVisualData,
        avgPoints: [PanelMovingAveragePoint],
        desiredXMarks: Int
    ) -> some View {
        let tz = store.currentTimeZone()
        let chartHeight: CGFloat = 132
        let points = visual.dailyBarPoints
        let domainStart = visual.dailyDomainStart
        let domainEnd = visual.dailyDomainEnd
        let xDomainEnd: Date? = domainEnd.map { end in
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            return cal.date(byAdding: .day, value: 1, to: end) ?? end
        }
        let slots = visual.dailyBuckets.map { (id: $0.id, date: $0.date, totalTokens: $0.totalTokens) }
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
            plotHeight: chartHeight - 24
        )

        let baseChart = Chart {
            ForEach(points) { point in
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
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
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
            AxisMarks(values: .automatic(desiredCount: desiredXMarks)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(DateParsingHelper.formatLocalMonthDay(date, timeZone: tz))
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
        }

        if let domainStart, let xDomainEnd {
            if let yUpper {
                baseChart
                    .chartYScale(domain: 0 ... yUpper)
                    .chartXScale(domain: domainStart ... xDomainEnd, range: .plotDimension(startPadding: 10, endPadding: 18))
                    .frame(height: chartHeight)
            } else {
                baseChart
                    .chartXScale(domain: domainStart ... xDomainEnd, range: .plotDimension(startPadding: 10, endPadding: 18))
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

    @ViewBuilder
    private func allTrendCard(visual: PanelUsageVisualData) -> some View {
        TonalCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("活动趋势")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 4)
                    Picker("视图", selection: $allTrendMode) {
                        ForEach(AllTrendMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 96)
                }

                switch allTrendMode {
                case .calendar:
                    if visual.heatmap.weeks.isEmpty {
                        Text("暂无日历数据")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(height: 80, alignment: .center)
                    } else {
                        PanelUsageHeatmapView(
                            model: visual.heatmap,
                            reduceTransparency: store.reduceTransparency,
                            hoveredDay: $hoveredHeatmapDay
                        )
                    }

                case .bar:
                    HStack {
                        Spacer(minLength: 0)
                        trendLegend(avgLabel: "4 周均值")
                    }

                    if visual.weeklyBarPoints.isEmpty {
                        Text("暂无周统计数据")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(height: 90, alignment: .center)
                    } else {
                        weeklyBarAndAverageChart(visual: visual)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func weeklyBarAndAverageChart(visual: PanelUsageVisualData) -> some View {
        let tz = store.currentTimeZone()
        let chartHeight: CGFloat = 132
        let weekCount = max(1, visual.weeklyBuckets.count)
        let barWidth = max(3.0, min(14.0, (240.0 / CGFloat(weekCount)) * 0.72))
        let domainStart = visual.weeklyBuckets.first?.weekStart
        let domainEnd: Date? = visual.weeklyBuckets.last.map { bucket in
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            return cal.date(byAdding: .day, value: 1, to: bucket.weekEnd) ?? bucket.weekEnd
        }
        let slots = visual.weeklyBuckets.map { (id: $0.id, date: $0.weekCenter, totalTokens: $0.totalTokens) }
        let avgValues = visual.fourWeekAveragePoints.map(\.averageTokens)
        let yUpper = PanelUsageVisualData.barChartYUpperBound(
            barTotals: slots.map(\.totalTokens),
            movingAverageValues: avgValues,
            headroomFactor: 1.24
        )
        let barLabels = PanelUsageVisualData.buildBarTopLabels(
            slots: slots,
            movingAverageValues: avgValues,
            yUpperBound: yUpper,
            plotHeight: chartHeight - 24
        )

        let baseChart = Chart {
            ForEach(visual.weeklyBarPoints) { point in
                BarMark(
                    x: .value("周", point.weekCenter),
                    y: .value("Token", Double(point.tokens)),
                    width: .fixed(barWidth)
                )
                .foregroundStyle(by: .value("家族", point.family.displayName))
            }

            ForEach(visual.fourWeekAveragePoints) { avg in
                LineMark(
                    x: .value("周", avg.date),
                    y: .value("4 周均值", avg.averageTokens)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .foregroundStyle(Color.primary.opacity(0.85))
            }

            if let last = visual.fourWeekAveragePoints.last {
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
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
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
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(DateParsingHelper.formatLocalMonthDay(date, timeZone: tz))
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
        }

        if let domainStart, let domainEnd {
            if let yUpper {
                baseChart
                    .chartYScale(domain: 0 ... yUpper)
                    .chartXScale(domain: domainStart ... domainEnd, range: .plotDimension(startPadding: 10, endPadding: 18))
                    .frame(height: chartHeight)
            } else {
                baseChart
                    .chartXScale(domain: domainStart ... domainEnd, range: .plotDimension(startPadding: 10, endPadding: 18))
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

    private func trendLegend(avgLabel: String?) -> some View {
        HStack(spacing: 6) {
            ForEach(ModelFamily.allCases, id: \.self) { family in
                HStack(spacing: 3) {
                    Circle()
                        .fill(ModelFamilyStyle.color(for: family))
                        .frame(width: 5.5, height: 5.5)
                    Text(family.displayName)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }

            if let avgLabel {
                HStack(spacing: 3) {
                    ZStack(alignment: .trailing) {
                        Capsule()
                            .fill(Color.primary.opacity(0.85))
                            .frame(width: 10, height: 1.5)
                        Circle()
                            .fill(Color.primary.opacity(0.85))
                            .frame(width: 3.5, height: 3.5)
                    }
                    Text(avgLabel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
        }
        .minimumScaleFactor(0.85)
    }

    @ViewBuilder
    private func topModelsCard(report: OverviewReport) -> some View {
        let classified = report.models
            .filter { !$0.isUnclassified }
            .sorted { ($0.totalTokens, $0.requests, $1.id) > ($1.totalTokens, $1.requests, $0.id) }
        let top5 = Array(classified.prefix(5))
        let remainingClassified = Array(classified.dropFirst(5))
        let unclassified = report.models.first { $0.isUnclassified }

        TonalCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                Text("主要模型")
                    .font(.system(size: 13, weight: .semibold))

                if top5.isEmpty && unclassified == nil {
                    Text("暂无模型明细")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(top5.enumerated()), id: \.element.id) { index, model in
                        if index > 0 {
                            HairlineDivider()
                        }
                        modelRow(model)
                    }

                    if !remainingClassified.isEmpty {
                        HairlineDivider()
                        remainingModelsDisclosureRow(remainingClassified)

                        if isRemainingModelsExpanded {
                            ForEach(remainingClassified) { model in
                                HairlineDivider()
                                modelRow(model)
                            }
                        }
                    }

                    if let unclassified {
                        HairlineDivider()
                        let costLabel = CostDisplayHelper.panelModelCostLabel(
                            totalCost: unclassified.estimatedCostUsd,
                            actualSpend: unclassified.actualSpendUsd,
                            supplementedCost: unclassified.supplementedCostUsd
                        )
                        let unclassifiedTitle = unclassified.requests > 0
                            ? "未归类（\(MetricFormatters.formatTokens(Int64(unclassified.requests))) 次）"
                            : "未归类"
                        HStack(spacing: 6) {
                            Text(unclassifiedTitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(MetricFormatters.formatTokens(unclassified.totalTokens))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Text(costLabel)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .hoverCard(id: unclassified.id) { PanelModelCardView(model: unclassified) }
                        .accessibilityValue(modelSourceTooltip(unclassified))
                    }
                }
            }
        }
    }

    private func remainingModelsDisclosureRow(_ remaining: [OverviewBreakdownRow]) -> some View {
        let restRequests = remaining.reduce(0) { SaturatingMath.addInt($0, $1.requests) }
        let restTokens = remaining.reduce(Int64(0)) { SaturatingMath.add($0, $1.totalTokens) }
        let restPresentCosts = remaining.compactMap(\.estimatedCostUsd).filter { $0.isFinite && $0 >= 0 }
        let restCost: Double? = restPresentCosts.isEmpty ? nil : restPresentCosts.reduce(0, +)
        let restActuals = remaining.compactMap(\.actualSpendUsd).filter { $0.isFinite && $0 >= 0 }
        let restActual: Double? = restActuals.isEmpty ? nil : restActuals.reduce(0, +)
        let restSupplemented = remaining.reduce(0.0) { $0 + max(0, $1.supplementedCostUsd) }
        let costLabel = CostDisplayHelper.panelModelCostLabel(
            totalCost: restCost,
            actualSpend: restActual,
            supplementedCost: restSupplemented
        )
        let titleText = PanelUsageStatusHelper.formatPanelRemainingModelsTitle(
            expanded: isRemainingModelsExpanded,
            remainingCount: remaining.count,
            totalRequests: restRequests,
            requestsLabel: MetricFormatters.formatTokens(Int64(restRequests))
        )

        return Button {
            withAnimation(store.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 1)) {
                isRemainingModelsExpanded.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isRemainingModelsExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 8)

                Text(titleText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text(MetricFormatters.formatTokens(restTokens))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Text(costLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(titleText)
        .accessibilityAddTraits(.isButton)
    }

    private func modelRow(_ model: OverviewBreakdownRow) -> some View {
        let family = model.family ?? .other
        let costLabel = CostDisplayHelper.panelModelCostLabel(
            totalCost: model.estimatedCostUsd,
            actualSpend: model.actualSpendUsd,
            supplementedCost: model.supplementedCostUsd
        )
        let isPureSupplemented = CostDisplayHelper.isPureSupplemented(
            totalCost: model.estimatedCostUsd,
            supplementedCost: model.supplementedCostUsd,
            actualSpend: model.actualSpendUsd
        )
        let costColor: Color = (model.estimatedCostUsd == nil || isPureSupplemented) ? .secondary : .primary

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle()
                    .fill(ModelFamilyStyle.color(for: family))
                    .frame(width: 6, height: 6)

                Text(TextSanitizer.sanitize(model.localizedDisplayName(locale: store.locale)))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)

                if model.sources.count > 1 {
                    Text("\(model.sources.count) 源")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))
                }

                Spacer(minLength: 4)

                Text(costLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(costColor)
                    .monospacedDigit()
            }

            HStack(spacing: 6) {
                let secondaryText = PanelUsageStatusHelper.formatPanelModelSecondaryText(
                    requests: model.requests,
                    requestsLabel: MetricFormatters.formatTokens(Int64(model.requests)),
                    tokensLabel: MetricFormatters.formatTokens(model.totalTokens)
                )
                Text(secondaryText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer(minLength: 4)
            }
            .padding(.leading, 12)
        }
        .contentShape(Rectangle())
        .hoverCard(id: model.id) { PanelModelCardView(model: model) }
        .accessibilityValue(modelSourceTooltip(model))
    }

    @ViewBuilder
    private func emptyOrLoadingCard(
        ocxState: SourceFetchState<UsageReport>,
        agyState: SourceFetchState<AgyTokenHistorySummary>,
        range: UsageRange,
        isComputing: Bool
    ) -> some View {
        let availability = store.snapshot.sourceAvailability
        let isOcxBusy = availability.isActive(.ocx) && ocxState.isRefreshing
        let isAgyBusy = availability.isActive(.agy) && agyState.isRefreshing
        let isHistoryRefreshing = (range == .all)
            && ((availability.isActive(.codex) && store.snapshot.codexTokenHistory.isRefreshing)
                || (availability.isActive(.claude) && store.snapshot.claudeHistory.isRefreshing))

        TonalCard(reduceTransparency: store.reduceTransparency) {
            HStack(spacing: 8) {
                if isComputing || isOcxBusy || isAgyBusy || isHistoryRefreshing {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在读取\(range.displayTitle)用量…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else if availability.isActive(.ocx), let err = ocxState.lastError {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err.shortDescription(locale: store.locale))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("重试") {
                        store.retrySource(.ocxUsage(range, .all))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                } else if availability.isActive(.agy), let agyErr = agyState.lastError, agyErr != .fileMissing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("agy \(agyErr.shortDescription(locale: store.locale))")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("重试") {
                        store.retrySource(.agyTokenHistory)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                } else if range == .all, availability.isActive(.codex), let codexErr = store.snapshot.codexTokenHistory.lastError, codexErr != .fileMissing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Codex \(codexErr.shortDescription(locale: store.locale))")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("重试") {
                        store.retrySource(.codexTokenHistory)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                } else if range == .all, availability.isActive(.claude), let claudeErr = store.snapshot.claudeHistory.lastError, claudeErr != .fileMissing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Claude Code \(claudeErr.shortDescription(locale: store.locale))")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("重试") {
                        store.retrySource(.claudeHistory)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                } else {
                    Text("暂无\(range.displayTitle)用量")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func modelSourceTooltip(_ model: OverviewBreakdownRow) -> String {
        var lines: [String] = []
        let safeDisplay = TextSanitizer.sanitize(model.localizedDisplayName(locale: store.locale))
        let exact = MetricFormatters.formatTokensExact(model.totalTokens)
        let eng = MetricFormatters.formatTokensEnglish(model.totalTokens)
        let cost = MetricFormatters.formatCostUsd(model.estimatedCostUsd)

        if CostDisplayHelper.isPureActualSpend(
            totalCost: model.estimatedCostUsd,
            actualSpend: model.actualSpendUsd,
            supplementedCost: model.supplementedCostUsd
        ) {
            lines.append("\(safeDisplay) · \(exact)（\(eng)）· 实付 \(cost)")
        } else if model.isFree && model.estimatedCostUsd == nil {
            lines.append("\(safeDisplay) · \(exact)（\(eng)）· 免费模型")
        } else {
            lines.append("\(safeDisplay) · \(exact)（\(eng)）· API 估算 \(cost) · 订阅非实付")
            if model.supplementedCostUsd > 0 {
                let prefix = CostDisplayHelper.isPureSupplemented(
                    totalCost: model.estimatedCostUsd,
                    supplementedCost: model.supplementedCostUsd,
                    actualSpend: model.actualSpendUsd
                ) ? "价目表补算" : "含价目表补算"
                lines.append("\(prefix)：\(MetricFormatters.formatCostUsd(model.supplementedCostUsd))")
            }
            if let actual = model.actualSpendUsd, actual >= 0 {
                lines.append("其中实付（DeepSeek）：\(MetricFormatters.formatCostUsd(actual))")
            }
        }
        if model.unpricedTokens > 0 {
            if model.estimatedCostUsd == nil {
                lines.append("无公开标价 · 未定价 \(MetricFormatters.formatTokensTooltip(model.unpricedTokens))")
            } else {
                lines.append("未定价 token：\(MetricFormatters.formatTokensTooltip(model.unpricedTokens))")
            }
        }

        if !model.sources.isEmpty {
            lines.append("来源明细：")
            for src in model.sources {
                let tok = MetricFormatters.formatTokens(src.totalTokens)
                let costPart: String
                if CostDisplayHelper.isPureActualSpend(
                    totalCost: src.estimatedCostUsd,
                    actualSpend: src.actualSpendUsd,
                    supplementedCost: src.supplementedCostUsd
                ) {
                    costPart = "实付 \(MetricFormatters.formatCostUsd(src.actualSpendUsd))"
                } else if src.supplementedCostUsd > 0 && abs((src.estimatedCostUsd ?? 0) - src.supplementedCostUsd) < 1e-9 {
                    costPart = "补算 \(MetricFormatters.formatCostUsd(src.supplementedCostUsd))"
                } else if src.supplementedCostUsd > 0 {
                    costPart = "估算 \(MetricFormatters.formatCostUsd(src.estimatedCostUsd))（含补算 \(MetricFormatters.formatCostUsd(src.supplementedCostUsd))）"
                } else if src.isFree && src.estimatedCostUsd == nil {
                    costPart = "免费"
                } else if src.unpricedTokens > 0 && src.estimatedCostUsd == nil {
                    costPart = "未定价"
                } else {
                    costPart = "API 估算 \(MetricFormatters.formatCostUsd(src.estimatedCostUsd))"
                }
                let cleanName = TextSanitizer.sanitize(src.displayName)
                if src.requests > 0 {
                    lines.append("\(cleanName) · \(src.requests) 次 · \(tok) · \(costPart)")
                } else {
                    lines.append("\(cleanName) · \(tok) · \(costPart)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

private struct PanelUsageHeatmapView: View {
    let model: OverviewHeatmapModel
    let reduceTransparency: Bool
    @Binding var hoveredDay: OverviewDayPoint?

    private static let spacing: CGFloat = 1.5
    private static let defaultPlotWidth: CGFloat = PanelMetrics.panelWidth - 2 * PanelMetrics.outerPadding - 24

    @State private var plotWidth: CGFloat = defaultPlotWidth

    var body: some View {
        let weekCount = max(1, model.weeks.count)
        let cellSize = PanelUsageVisualData.heatmapCellSize(
            weekCount: weekCount,
            availableWidth: plotWidth,
            spacing: Self.spacing,
            minSize: 4,
            maxSize: 14
        )
        let pitch = cellSize + Self.spacing
        let gridWidth = CGFloat(weekCount) * cellSize + CGFloat(max(0, weekCount - 1)) * Self.spacing
        let cornerRadius: CGFloat = cellSize <= 5.0 ? 1.0 : (cellSize <= 7.0 ? 1.5 : 2.0)
        let visibleLabels = filteredMonthLabels(pitch: pitch, gridWidth: gridWidth)

        VStack(alignment: .leading, spacing: 6) {
            heatmapGridContent(
                cellSize: cellSize,
                pitch: pitch,
                gridWidth: gridWidth,
                cornerRadius: cornerRadius,
                visibleLabels: visibleLabels
            )
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                if newWidth > 0 {
                    plotWidth = newWidth
                }
            }

            HStack {
                if let hoveredDay {
                    let tokText = MetricFormatters.formatTokens(hoveredDay.totalTokens)
                    let costText = hoveredDay.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
                    Text("\(hoveredDay.date) · \(tokText) · \(costText)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                HStack(spacing: 3) {
                    Text("少")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    HStack(spacing: Self.spacing) {
                        ForEach(0..<5, id: \.self) { level in
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(cellColor(level: level))
                                .frame(width: 7, height: 7)
                        }
                    }
                    Text("多")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func heatmapGridContent(
        cellSize: CGFloat,
        pitch: CGFloat,
        gridWidth: CGFloat,
        cornerRadius: CGFloat,
        visibleLabels: [(label: OverviewHeatmapMonthLabel, offsetX: CGFloat)]
    ) -> some View {
        let gridBody = VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .leading) {
                Color.clear
                    .frame(width: gridWidth, height: 12)

                ForEach(visibleLabels, id: \.label.id) { entry in
                    Text(entry.label.title)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize()
                        .offset(x: entry.offsetX)
                }
            }

            Canvas { context, _ in
                for (column, week) in model.weeks.enumerated() {
                    for (row, cell) in week.cells.enumerated() where cell.inWindow {
                        let cellRect = CGRect(
                            x: CGFloat(column) * pitch,
                            y: CGFloat(row) * pitch,
                            width: cellSize,
                            height: cellSize
                        )
                        context.fill(
                            Path(roundedRect: cellRect, cornerRadius: cornerRadius, style: .continuous),
                            with: .color(cellColor(level: cell.level))
                        )
                    }
                }
            }
            .frame(width: gridWidth, height: 7 * pitch - Self.spacing)
            .overlay(alignment: .topLeading) {
                if let position = hoveredDay.flatMap({ model.cellPosition(of: $0.date) }) {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.65), lineWidth: 1)
                        .frame(width: cellSize, height: cellSize)
                        .offset(x: CGFloat(position.column) * pitch, y: CGFloat(position.row) * pitch)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    let day = model.day(at: location, pitch: pitch)
                    if day?.date != hoveredDay?.date {
                        hoveredDay = day
                    }
                case .ended:
                    hoveredDay = nil
                }
            }
            .hoverCard(hoveredTooltipText)
        }

        if gridWidth > plotWidth + 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                gridBody
            }
            .defaultScrollAnchor(.trailing)
        } else {
            gridBody
        }
    }

    private func filteredMonthLabels(pitch: CGFloat, gridWidth: CGFloat) -> [(label: OverviewHeatmapMonthLabel, offsetX: CGFloat)] {
        var result: [(label: OverviewHeatmapMonthLabel, offsetX: CGFloat)] = []
        var lastOffsetX: CGFloat = -1000
        let minLabelGap: CGFloat = 24
        let maxOffsetX = max(0, gridWidth - 22)

        for item in model.monthLabels {
            let rawX = min(CGFloat(item.columnIndex) * pitch, maxOffsetX)
            if rawX - lastOffsetX >= minLabelGap {
                result.append((item, rawX))
                lastOffsetX = rawX
            }
        }
        return result
    }

    private var hoveredTooltipText: String {
        guard let day = hoveredDay else { return "" }
        let tokText = MetricFormatters.formatTokensTooltip(day.totalTokens)
        let costText = day.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" } ?? "—"
        return "\(day.date)\nToken：\(tokText)\nAPI 估算：\(costText)"
    }

    private func cellColor(level: Int) -> Color {
        switch level {
        case 1: return Color.accentColor.opacity(0.26)
        case 2: return Color.accentColor.opacity(0.48)
        case 3: return Color.accentColor.opacity(0.74)
        case 4: return Color.accentColor
        default: return Color.primary.opacity(reduceTransparency ? 0.10 : 0.06)
        }
    }
}
