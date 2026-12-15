import Charts
import QuotaDesign
import QuotaShared
import SwiftUI

struct UsageScreen: View {
    let store: CompanionStore
    @Binding var range: CompanionUsageRange

    var body: some View {
        SnapshotScreen(title: "用量", store: store, freshnessMetric: .usage) { snapshot, now in
            Picker("范围", selection: $range) {
                ForEach(CompanionUsageRange.allCases, id: \.self) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: range)
            if let summary = snapshot.usage(for: range, at: now) {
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
                if !summary.models.isEmpty {
                    ModelUsageSection(models: summary.models)
                }
            } else {
                ContentUnavailableView("暂无用量数据", systemImage: "chart.bar")
            }
        }
    }
}

private extension CompanionUsageRange {
    var title: String {
        switch self {
        case .today: "今日"
        case .sevenDays: "7 天"
        case .thirtyDays: "30 天"
        case .all: "全部"
        }
    }
}

private enum UsageText {
    static func estimatedCost(_ amount: Double?) -> String {
        guard let amount else {
            return "—"
        }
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
                Text("Token").font(.headline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .accessibilityElement(children: .combine)
            FamilyUsageCard(range: range, activity: activity)
            Divider()
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                metric("请求", MetricFormatters.formatTokensExact(Int64(summary.requests)))
                metric("API 估算", UsageText.estimatedCost(summary.estimatedCostUsd))
                metric("缓存命中", MetricFormatters.formatPercent(summary.cacheHitRate))
            }
        }
        .cardSurface(vertical: 20)
    }

    private func metric(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(text)
                .font(QuotaStyle.number(.headline))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct FamilyTotal: Identifiable {
    let family: CompanionModelFamily
    let tokens: Int64

    var id: CompanionModelFamily { family }
}

private struct FamilyUsageCard: View {
    let range: CompanionUsageRange
    let activity: CompanionActivity
    @State private var showsCalendar = true

    var body: some View {
        let totals = CompanionModelFamily.allCases
            .map { family in
                FamilyTotal(family: family, tokens: activity.days.reduce(Int64(0)) {
                    SaturatingMath.add($0, $1.families[family, default: 0])
                })
            }
            .filter { $0.tokens > 0 }
        if !totals.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if range == .all {
                    HStack {
                        Text(showsCalendar ? "每日活动" : "每周趋势").font(.headline)
                        Spacer()
                        Picker("图表", selection: $showsCalendar) {
                            Text("日历").tag(true)
                            Text("柱状").tag(false)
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
                FamilyLegend(totals: totals)
            }
        }
    }
}

private struct ActivityCalendar: View {
    let activity: CompanionActivity
    @State private var selected: Date?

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
                    Text(selected, format: .dateTime.year().month().day())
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
                                    if let day = components.day, day <= 7, let month = components.month {
                                        Text("\(month)月").font(.caption2).foregroundStyle(.secondary).fixedSize()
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
                        .accessibilityLabel(Text(week.date, format: .dateTime.month().day()))
                        .accessibilityValue("本周 \(MetricFormatters.formatTokens(week.total)) Token")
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

    var body: some View {
        let peak = buckets.max { $0.total < $1.total }?.total ?? 1
        let unit: Calendar.Component = weekly ? .weekOfYear : .day
        let labelPeak = buckets.last { $0.total == peak }?.date
        if buckets.last?.average != nil {
            HStack(spacing: 6) {
                Capsule().fill(.primary).frame(width: 16, height: 2)
                Text(weekly ? "4 周均值" : "7 日均值").font(.caption.weight(.medium))
            }
            .foregroundStyle(.secondary)
        }
        Chart {
            ForEach(buckets) { bucket in
                ForEach(CompanionModelFamily.allCases, id: \.self) { family in
                    if let tokens = bucket.families[family], tokens > 0 {
                        BarMark(
                            x: .value("日期", bucket.date, unit: unit, calendar: CompanionActivity.calendar),
                            y: .value("Token", Double(tokens))
                        )
                        .foregroundStyle(by: .value("模型", family.displayName))
                        .cornerRadius(3)
                    }
                }
                if let average = bucket.average {
                    LineMark(
                        x: .value("日期", bucket.date, unit: unit, calendar: CompanionActivity.calendar),
                        y: .value("均值", average),
                        series: .value("趋势", "均值")
                    )
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .lineStyle(StrokeStyle(lineWidth: 1.7, lineJoin: .round))
                }
                if bucket.total > 0 && (buckets.count <= 7 || bucket.date == labelPeak) {
                    PointMark(
                        x: .value("日期", bucket.date, unit: unit, calendar: CompanionActivity.calendar),
                        y: .value("Token", max(Double(bucket.total), bucket.average ?? 0))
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
            domain: CompanionModelFamily.allCases.map(\.displayName),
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
                AxisValueLabel(format: .dateTime.month(.defaultDigits).day(), centered: true)
            }
        }
        .environment(\.timeZone, .gmt)
        .environment(\.calendar, CompanionActivity.calendar)
        .frame(height: 178)
    }
}

private struct FamilyShareBar: View {
    let totals: [FamilyTotal]

    var body: some View {
        Chart(totals) { total in
            BarMark(x: .value("Token", Double(total.tokens)), stacking: .normalized)
                .foregroundStyle(total.family.color)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .frame(height: 18)
        .clipShape(.capsule)
    }
}

private struct FamilyLegend: View {
    let totals: [FamilyTotal]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                items
            }
            VStack(alignment: .leading, spacing: 8) {
                items
            }
        }
    }

    private var items: some View {
        ForEach(totals) { total in
            HStack(spacing: 6) {
                Circle()
                    .fill(total.family.color)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(total.family.displayName)
                        .foregroundStyle(.secondary)
                    Text(MetricFormatters.formatTokens(total.tokens))
                        .font(QuotaStyle.number(.subheadline))
                }
            }
            .font(.caption)
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct ModelUsageSection: View {
    let models: [CompanionModelRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("模型", systemImage: "cpu")
                .font(.headline)
                .padding(.horizontal, 4)
                .padding(.top, 8)
            VStack(spacing: 0) {
                let sorted = models.sorted { $0.totalTokens > $1.totalTokens }
                ForEach(Array(sorted.enumerated()), id: \.offset) { index, model in
                    if index > 0 {
                        Divider()
                    }
                    ModelUsageRow(model: model, maximum: sorted.first?.totalTokens ?? 0)
                }
            }
            .cardSurface(vertical: 4)
        }
    }
}

private struct ModelUsageRow: View {
    let model: CompanionModelRow
    let maximum: Int64
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        VStack(spacing: 10) {
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.displayName).font(.body.weight(.medium))
                    Text("\(MetricFormatters.formatTokensExact(Int64(model.requests))) 次请求")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if !size.isAccessibilitySize { Spacer(minLength: 4) }
                VStack(alignment: size.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                    Text(MetricFormatters.formatTokens(model.totalTokens))
                        .font(QuotaStyle.number(.body))
                    Text(UsageText.estimatedCost(model.estimatedCostUsd))
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if maximum > 0 {
                QuotaBar(fraction: Double(model.totalTokens) / Double(maximum), tint: model.family.color, height: 4)
            }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}
