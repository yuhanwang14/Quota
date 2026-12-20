import Charts
import QuotaDesign
import QuotaShared
import SwiftUI

struct UsageScreen: View {
    let store: CompanionStore
    @Binding var range: CompanionUsageRange

    var body: some View {
        SnapshotScreen(title: "phone.usage.title", store: store, freshnessMetric: .usage) { snapshot, now in
            Picker("phone.usage.range.label", selection: $range) {
                ForEach(CompanionUsageRange.allCases, id: \.self) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: range)
            let summary = snapshot.usage(for: range, at: now)
            if let summary {
                UsageSummaryCard(
                    summary: summary,
                    range: range,
                    activity: CompanionActivity(
                        points: summary.daily,
                        range: range,
                        asOf: snapshot.generatedAt,
                        timeZone: TimeZone(identifier: snapshot.timeZoneIdentifier) ?? .gmt
                    )
                )
                let rank = CompanionModelRanking(models: summary.allModels)
                if !rank.top.isEmpty || !rank.unclassified.isEmpty {
                    ModelUsageSection(rank: rank)
                        .id(range)
                }
            } else {
                ContentUnavailableView("phone.usage.empty", systemImage: "chart.bar")
            }
        }
    }
}

private extension CompanionUsageRange {
    var title: LocalizedStringKey {
        switch self {
        case .today: "phone.usage.range.today"
        case .sevenDays: "phone.usage.range.seven_days"
        case .thirtyDays: "phone.usage.range.thirty_days"
        case .all: "phone.usage.range.all"
        }
    }
}

private enum UsageText {
    static func estimatedCost(_ amount: Double?) -> String {
        guard let amount else {
            return "—"
        }
        if amount == 0 { return MetricFormatters.formatCostUsd(amount) }
        return "~\(MetricFormatters.formatCostUsd(amount))"
    }
}

private struct UsageSummaryCard: View {
    let summary: CompanionUsageSummary
    let range: CompanionUsageRange
    let activity: CompanionActivity
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(MetricFormatters.formatTokens(summary.totalTokens))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : QuotaStyle.transition, value: summary.totalTokens)
                Text(summary.totalTokens == 1 ? "phone.usage.tokens_unit.one" : "phone.usage.tokens_unit").font(.headline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .accessibilityElement(children: .combine)
            FamilyUsageCard(summary: summary, range: range, activity: activity)
            Divider()
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                metric("phone.usage.metric.requests", MetricFormatters.formatTokensExact(Int64(summary.requests)))
                metric("phone.usage.metric.api_estimate", UsageText.estimatedCost(summary.estimatedCostUsd))
                metric("phone.usage.metric.cache_hit", MetricFormatters.formatPercent(summary.cacheHitRate))
            }
        }
        .cardSurface(vertical: 20)
    }

    private func metric(_ title: LocalizedStringKey, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(text)
                .font(QuotaStyle.number(.headline))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct FamilyUsageCard: View {
    let summary: CompanionUsageSummary
    @State private var selected: FamilyUsage?
    let range: CompanionUsageRange
    let activity: CompanionActivity
    @State private var showsCalendar = true

    var body: some View {
        let totals = summary.familyUsage
        if !totals.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if range == .all {
                    HStack {
                        Text(showsCalendar ? LocalizedStringKey("phone.usage.chart.daily_activity") : LocalizedStringKey("phone.usage.chart.weekly_trend")).font(.headline)
                        Spacer()
                        Picker("phone.usage.chart.mode", selection: $showsCalendar) {
                            Text("phone.usage.chart.calendar").tag(true)
                            Text("phone.usage.chart.bar").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 148)
                    }
                }
                if range == .all && showsCalendar {
                    ActivityCalendar(activity: activity)
                } else if range == .today {
                    FamilyShareBar(totals: totals)
                } else {
                    DailyUsageChart(buckets: range == .all ? activity.weeks : activity.days, weekly: range == .all)
                }
                FamilyUsageGrid(totals: totals) { selected = $0 }
                    .sheet(item: $selected) { item in
                        FamilyUsageDetail(family: item.family, summary: summary)
                            .presentationDetents([.medium, .large])
                    }
                    #if DEBUG && targetEnvironment(simulator)
                    .onAppear {
                        let args = ProcessInfo.processInfo.arguments
                        guard let index = args.firstIndex(of: "--preview-family") else { return }
                        let family = args.dropFirst(index + 1).first.flatMap(CompanionModelFamily.init(rawValue:)) ?? .qwen
                        selected = totals.first { $0.family == family }
                    }
                    #endif
            }
        }
    }
}

private struct ActivityCalendar: View {
    let activity: CompanionActivity
    @State private var selected: Date?
    @Environment(\.locale) private var locale

    var body: some View {
        let columns = activity.weeks
        let days = Dictionary(uniqueKeysWithValues: activity.days.map { ($0.date, $0.total) })
        let peak = max(1, days.values.max() ?? 0)
        let calendar = CompanionActivity.calendar
        let cell: CGFloat = 10
        let gap: CGFloat = 2
        let pitch = cell + gap
        VStack(alignment: .leading, spacing: 8) {
            if let selected, let total = days[selected] {
                HStack {
                    Text(selected, format: .dateTime.year().month().day().locale(locale))
                    Spacer()
                    Text(MetricFormatters.formatTokens(total)).monospacedDigit()
                }
                .font(.subheadline.weight(.medium))
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: gap) {
                    ForEach(columns) { week in
                        let components = calendar.dateComponents([.day, .month], from: week.date)
                        VStack(spacing: gap) {
                            Color.clear.frame(width: cell, height: 18)
                                .overlay(alignment: .leading) {
                                    if let day = components.day, day <= 7 {
                                        Text(week.date, format: .dateTime.month(.abbreviated).locale(locale))
                                            .font(.caption2).foregroundStyle(.secondary).fixedSize()
                                    }
                                }
                            ForEach(0..<7, id: \.self) { offset in
                                if let date = calendar.date(byAdding: .day, value: offset, to: week.date) {
                                    let total = days[date]
                                    let intensity = sqrt(Double(total ?? 0) / Double(peak))
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(total == nil ? Color.clear : (total == 0 ? Color.secondary.opacity(0.12) : Color.accentColor.opacity(0.2 + 0.8 * intensity)))
                                        .frame(width: cell, height: cell)
                                        .overlay {
                                            if selected == date {
                                                RoundedRectangle(cornerRadius: 2).stroke(Color.primary, lineWidth: 1.5)
                                            }
                                        }
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(week.date, format: .dateTime.month().day().locale(locale)))
                        .accessibilityValue(
                            AppLocalization.format(
                                week.total == 1 ? "phone.usage.calendar.week_accessibility.one" : "phone.usage.calendar.week_accessibility",
                                bundle: .main,
                                locale: locale,
                                MetricFormatters.formatTokens(week.total)
                            )
                        )
                    }
                }
                .padding(.trailing, 16)
                .contentShape(Rectangle())
                .onTapGesture { location in
                    let col = Int(location.x / pitch)
                    let row = Int(floor((location.y - 20) / pitch))
                    guard columns.indices.contains(col), (0..<7).contains(row),
                          let date = calendar.date(byAdding: .day, value: row, to: columns[col].date),
                          days[date] != nil else { return }
                    selected = selected == date ? nil : date
                }
            }
            .defaultScrollAnchor(.trailing, for: .initialOffset)
            .scrollIndicators(.hidden)
        }
        .environment(\.timeZone, .gmt)
        .environment(\.calendar, calendar)
    }
}

private struct DailyUsageChart: View {
    let buckets: [CompanionActivity.Bucket]
    let weekly: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        let peak = buckets.max { $0.total < $1.total }?.total ?? 1
        let unit: Calendar.Component = weekly ? .weekOfYear : .day
        let labelPeak = buckets.last { $0.total == peak }?.date
        let dateAxis = AppLocalization.string("phone.usage.chart.axis_date", bundle: .main, locale: locale)
        let tokensAxis = AppLocalization.string("phone.usage.chart.axis_tokens", bundle: .main, locale: locale)
        let modelAxis = AppLocalization.string("phone.usage.chart.axis_model", bundle: .main, locale: locale)
        let averageAxis = AppLocalization.string("phone.usage.chart.axis_average", bundle: .main, locale: locale)
        let trendAxis = AppLocalization.string("phone.usage.chart.axis_trend", bundle: .main, locale: locale)
        let averageSeries = AppLocalization.string("phone.usage.chart.series_average", bundle: .main, locale: locale)
        if buckets.last?.average != nil {
            HStack(spacing: 6) {
                Capsule().fill(.primary).frame(width: 16, height: 2)
                Text(weekly ? "phone.usage.chart.four_week_avg" : "phone.usage.chart.seven_day_avg").font(.caption.weight(.medium))
            }
            .foregroundStyle(.secondary)
        }
        Chart {
            ForEach(buckets) { bucket in
                ForEach(CompanionModelFamily.allCases, id: \.self) { family in
                    if let tokens = bucket.families[family], tokens > 0 {
                        BarMark(
                            x: .value(dateAxis, bucket.date, unit: unit, calendar: CompanionActivity.calendar),
                            y: .value(tokensAxis, Double(tokens))
                        )
                        .foregroundStyle(by: .value(modelAxis, family.displayName(locale: locale)))
                        .cornerRadius(3)
                    }
                }
                if let average = bucket.average {
                    LineMark(
                        x: .value(dateAxis, bucket.date, unit: unit, calendar: CompanionActivity.calendar),
                        y: .value(averageAxis, average),
                        series: .value(trendAxis, averageSeries)
                    )
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .lineStyle(StrokeStyle(lineWidth: 1.7, lineJoin: .round))
                }
                if bucket.total > 0 && (buckets.count <= 7 || bucket.date == labelPeak) {
                    PointMark(
                        x: .value(dateAxis, bucket.date, unit: unit, calendar: CompanionActivity.calendar),
                        y: .value(tokensAxis, max(Double(bucket.total), bucket.average ?? 0))
                    )
                    .opacity(0)
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit, y: .disabled)) {
                        Text(MetricFormatters.formatTokens(bucket.total))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
        }
        .chartForegroundStyleScale(
            domain: CompanionModelFamily.allCases.map { $0.displayName(locale: locale) },
            range: CompanionModelFamily.allCases.map(\.color)
        )
        .chartYScale(domain: 0 ... Double(max(peak, 1)) * 1.24)
        .chartXScale(domain: (buckets.first?.date ?? .distantPast)...(CompanionActivity.calendar.date(
            byAdding: unit, value: 1, to: buckets.last?.date ?? .distantPast
        ) ?? .distantFuture))
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel {
                    if let tokens = value.as(Double.self) {
                        Text(MetricFormatters.formatTokens(fromDouble: tokens))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.month(.defaultDigits).day().locale(locale), centered: true)
            }
        }
        .environment(\.timeZone, .gmt)
        .environment(\.calendar, CompanionActivity.calendar)
        .frame(height: 178)
    }
}

private struct FamilyShareBar: View {
    let totals: [FamilyUsage]
    @Environment(\.locale) private var locale

    var body: some View {
        let tokensAxis = AppLocalization.string("phone.usage.chart.axis_tokens", bundle: .main, locale: locale)
        Chart(totals) { total in
            BarMark(x: .value(tokensAxis, Double(total.tokens)), stacking: .normalized)
                .foregroundStyle(total.family.color)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .frame(height: 18)
        .clipShape(.capsule)
    }
}

private struct FamilyUsageDetail: View {
    let family: CompanionModelFamily
    let summary: CompanionUsageSummary
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let tokens = summary.familyUsage.first { $0.family == family }?.tokens ?? 0
        let fraction = min(1, Double(tokens) / Double(max(1, summary.totalTokens)))
        let rows = summary.allModels.filter { $0.family == family }
            .sorted { ($0.totalTokens, $0.requests) > ($1.totalTokens, $1.requests) }
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        let layout = size.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading))
                            : AnyLayout(HStackLayout(spacing: 10))
                        layout {
                            ModelBrandMark(family, size: 30)
                            Text(MetricFormatters.formatTokens(tokens))
                                .font(QuotaStyle.number(.title2))
                            if !size.isAccessibilitySize { Spacer(minLength: 4) }
                            Text(MetricFormatters.formatPercent(fraction))
                                .font(QuotaStyle.number(.headline))
                                .foregroundStyle(.secondary)
                        }
                        QuotaBar(fraction: fraction, tint: family.color, height: 7)
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                } header: {
                    Text(summary.range.title)
                }
                if !rows.isEmpty {
                    Section("phone.usage.models.title") {
                        ForEach(rows.indices, id: \.self) { index in
                            let model = rows[index]
                            ModelUsageMetrics(
                                title: Text(verbatim: model.localizedDisplayName(locale: locale)),
                                requests: model.requests,
                                tokens: model.totalTokens,
                                estimatedCostUsd: model.estimatedCostUsd
                            )
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .navigationTitle(family.providerTitle(locale: locale))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
    }
}

private struct ModelUsageSection: View {
    let rank: CompanionModelRanking
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    var body: some View {
        let maximum = rank.top.first?.totalTokens ?? 0
        VStack(alignment: .leading, spacing: QuotaStyle.small) {
            Label("phone.usage.models.title", systemImage: "cpu")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 4)
                .padding(.top, QuotaStyle.small)
            VStack(spacing: 0) {
                rows(rank.top, maximum: maximum)
                if !rank.remaining.isEmpty {
                    Divider()
                    remainingButton
                    if expanded {
                        rows(rank.remaining, maximum: maximum, leadingDivider: true)
                    }
                }
                rows(rank.unclassified, leadingDivider: !rank.top.isEmpty)
                    .foregroundStyle(.secondary)
            }
            .cardSurface(vertical: 4)
        }
    }

    private func rows(_ models: [CompanionModelRow], maximum: Int64? = nil, leadingDivider: Bool = false) -> some View {
        ForEach(models.indices, id: \.self) { index in
            let model = models[index]
            if leadingDivider || index > 0 {
                Divider()
            }
            VStack(spacing: 10) {
                HStack(alignment: .top, spacing: 9) {
                    ModelBrandMark(model.family, size: 19)
                        .padding(.top, 1)
                    ModelUsageMetrics(
                        title: Text(verbatim: model.localizedDisplayName(locale: locale)),
                        requests: model.requests,
                        tokens: model.totalTokens,
                        estimatedCostUsd: model.estimatedCostUsd
                    )
                }
                if let maximum, maximum > 0 {
                    QuotaBar(fraction: Double(model.totalTokens) / Double(maximum), tint: model.family.color, height: 4)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 14)
            .accessibilityElement(children: .combine)
        }
    }

    private var remainingButton: some View {
        let count = rank.remaining.count
        let title = expanded
            ? LocalizedStringResource("phone.usage.models.collapse_remaining", defaultValue: "Collapse \(count) other models")
            : LocalizedStringResource("phone.usage.models.expand_remaining", defaultValue: "\(count) other models")
        return Button {
            withAnimation(reduceMotion ? nil : QuotaStyle.transition) { expanded.toggle() }
        } label: {
            HStack(spacing: QuotaStyle.small) {
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                    .accessibilityHidden(true)
                ModelUsageMetrics(
                    title: Text(title),
                    requests: rank.remainingRequests,
                    tokens: rank.remainingTokens,
                    estimatedCostUsd: rank.remainingCostUsd
                )
            }
            .padding(.vertical, QuotaStyle.medium)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(expanded ? LocalizedStringKey("phone.accessibility.expanded") : LocalizedStringKey("phone.accessibility.collapsed")))
        .sensoryFeedback(.selection, trigger: expanded)
    }
}

private struct ModelUsageMetrics: View {
    let title: Text
    let requests: Int
    let tokens: Int64
    let estimatedCostUsd: Double?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: QuotaStyle.medium))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                title.font(.body.weight(.medium))
                Text(LocalizedStringResource("phone.usage.model.requests", defaultValue: "\(requests) requests"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !stacked { Spacer(minLength: 4) }
            VStack(alignment: stacked ? .leading : .trailing, spacing: 3) {
                Text(MetricFormatters.formatTokens(tokens))
                    .font(QuotaStyle.number(.body))
                    .accessibilityLabel(Text(LocalizedStringResource("phone.usage.model.tokens", defaultValue: "\(tokens) tokens")))
                if estimatedCostUsd != 0 {
                    let cost = UsageText.estimatedCost(estimatedCostUsd)
                    Text(cost)
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        .accessibilityLabel(Text(LocalizedStringResource("phone.usage.model.api_estimate", defaultValue: "API estimate \(cost)")))
                }
            }
            .layoutPriority(1)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
