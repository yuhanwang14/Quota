import Charts
import QuotaShared
import SwiftUI

struct UsageScreen: View {
    let store: CompanionStore
    @State private var range: CompanionUsageRange = .sevenDays

    var body: some View {
        SnapshotScreen(title: "用量", store: store) { snapshot, _ in
            Picker("范围", selection: $range) {
                ForEach(CompanionUsageRange.allCases, id: \.self) { range in
                    Text(range.title).tag(range)
                }
            }
            .pickerStyle(.segmented)
            if let summary = snapshot.usage(for: range) {
                UsageMetricsGrid(summary: summary)
                FamilyUsageCard(points: summary.daily)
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

private extension CompanionDailyPoint {
    func tokens(for family: CompanionModelFamily) -> Int64 {
        switch family {
        case .claude: claudeTokens
        case .gpt: gptTokens
        case .gemini: geminiTokens
        case .other: otherTokens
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

private struct UsageMetricsGrid: View {
    let summary: CompanionUsageSummary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columnCount = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columnCount), spacing: 12) {
            MetricCard(title: "请求", symbol: "arrow.up.arrow.down", value: MetricFormatters.formatTokensExact(Int64(summary.requests)))
            MetricCard(title: "Token", symbol: "square.stack.3d.up", value: MetricFormatters.formatTokens(summary.totalTokens))
            MetricCard(title: "API 估算", symbol: "dollarsign.circle", value: UsageText.estimatedCost(summary.estimatedCostUsd))
            MetricCard(title: "缓存命中", symbol: "bolt.circle", value: MetricFormatters.formatPercent(summary.cacheHitRate))
        }
    }
}

private struct MetricCard: View {
    let title: String
    let symbol: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .cardSurface()
        .accessibilityElement(children: .combine)
    }
}

private struct FamilyTotal: Identifiable {
    let family: CompanionModelFamily
    let tokens: Int64

    var id: CompanionModelFamily { family }
}

private struct FamilyUsageCard: View {
    let points: [CompanionDailyPoint]

    var body: some View {
        let totals = CompanionModelFamily.allCases
            .map { family in
                FamilyTotal(family: family, tokens: points.reduce(Int64(0)) { SaturatingMath.add($0, $1.tokens(for: family)) })
            }
            .filter { $0.tokens > 0 }
        if !totals.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if points.count > 1 {
                    DailyUsageChart(points: points)
                } else {
                    FamilyShareBar(totals: totals)
                }
                FamilyLegend(totals: totals)
            }
            .cardSurface()
        }
    }
}

private enum UsageDay {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    static func parse(_ text: String) -> Date? {
        try? Date(text, strategy: Date.ISO8601FormatStyle().year().month().day())
    }
}

private struct DailyUsageChart: View {
    let points: [CompanionDailyPoint]

    private static let labelEveryBarLimit = 14
    private static let labelHeadroom = 1.24

    private struct Segment: Identifiable {
        let day: Date
        let family: CompanionModelFamily
        let tokens: Double

        var id: String { "\(day.timeIntervalSinceReferenceDate)/\(family.rawValue)" }
    }

    private struct DayTotal: Identifiable {
        let day: Date
        let tokens: Int64

        var id: Date { day }
    }

    var body: some View {
        let totals = dayTotals
        let peakTokens = totals.map(\.tokens).max() ?? 0
        Chart {
            ForEach(segments) { segment in
                BarMark(
                    x: .value("日期", segment.day, unit: .day),
                    y: .value("Token", segment.tokens)
                )
                .foregroundStyle(by: .value("模型", segment.family.displayName))
            }
            ForEach(labeledTotals(totals)) { total in
                PointMark(
                    x: .value("日期", total.day, unit: .day),
                    y: .value("Token", Double(total.tokens))
                )
                .opacity(0)
                .annotation(position: .top, alignment: .center, spacing: 2) {
                    Text(MetricFormatters.formatTokens(total.tokens))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .chartForegroundStyleScale(
            domain: CompanionModelFamily.allCases.map(\.displayName),
            range: CompanionModelFamily.allCases.map(\.color)
        )
        .chartYScale(domain: 0 ... Double(max(peakTokens, 1)) * Self.labelHeadroom)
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
        .environment(\.calendar, UsageDay.calendar)
        .frame(height: 220)
    }

    private var segments: [Segment] {
        points.flatMap { point -> [Segment] in
            guard let day = UsageDay.parse(point.date) else {
                return []
            }
            return CompanionModelFamily.allCases.compactMap { family in
                let tokens = point.tokens(for: family)
                return tokens > 0 ? Segment(day: day, family: family, tokens: Double(tokens)) : nil
            }
        }
    }

    private var dayTotals: [DayTotal] {
        points.compactMap { point in
            guard let day = UsageDay.parse(point.date) else {
                return nil
            }
            let tokens = CompanionModelFamily.allCases.reduce(Int64(0)) { SaturatingMath.add($0, point.tokens(for: $1)) }
            return DayTotal(day: day, tokens: tokens)
        }
    }

    private func labeledTotals(_ totals: [DayTotal]) -> [DayTotal] {
        let nonZeroTotals = totals.filter { $0.tokens > 0 }
        guard nonZeroTotals.count > Self.labelEveryBarLimit, let peakTokens = nonZeroTotals.map(\.tokens).max() else {
            return nonZeroTotals
        }
        return Array(nonZeroTotals.filter { $0.tokens == peakTokens }.suffix(1))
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
            HStack(spacing: 16) {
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
                Text(total.family.displayName)
                    .foregroundStyle(.secondary)
                Text(MetricFormatters.formatTokens(total.tokens))
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            .font(.subheadline)
            .fixedSize()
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
                ForEach(Array(models.sorted { $0.totalTokens > $1.totalTokens }.enumerated()), id: \.offset) { index, model in
                    if index > 0 {
                        Divider()
                    }
                    ModelUsageRow(model: model)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
        }
    }
}

private struct ModelUsageRow: View {
    let model: CompanionModelRow

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(model.family.color)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text("\(MetricFormatters.formatTokensExact(Int64(model.requests))) 次请求")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(MetricFormatters.formatTokens(model.totalTokens))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                Text(UsageText.estimatedCost(model.estimatedCostUsd))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
