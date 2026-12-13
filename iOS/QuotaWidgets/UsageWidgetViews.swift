import QuotaDesign
import QuotaShared
import SwiftUI
import WidgetKit

struct FamilyDashboard: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("剩余额度").font(.headline)
                Spacer()
                WidgetFreshness(snapshot: snapshot, now: now)
            }
            HStack(spacing: 12) {
                ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                    let ring = snapshot.ring(for: family)
                    QuotaInstrument(family: family, fraction: ring?.remainingFraction,
                                    alert: ring?.alertLevel ?? .none, compact: true)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: 92)
        }
    }
}

struct DashboardWidget: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        VStack(spacing: 12) {
            Link(destination: GlanceDestination.quota.url) {
                FamilyDashboard(snapshot: snapshot, now: now)
            }
            Divider()
            Link(destination: GlanceDestination.usage.url) {
                HStack(spacing: 16) {
                    UsageNumbers(report: snapshot.currentDay(at: now))
                    WeekBars(snapshot: snapshot)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: CompanionSnapshot
    let now: Date

    var weekly = false

    var body: some View {
        let report = weekly ? snapshot.usage(for: .sevenDays) : snapshot.currentDay(at: now)
        let period = weekly ? "近 7 天" : "今日"
        let tokens = MetricFormatters.formatOptionalTokens(report?.totalTokens)
        switch family {
        #if os(iOS)
        case .accessoryInline:
            Label("\(period) \(tokens) Token", systemImage: snapshot.isStale(now: now) ? "clock" : "chart.bar.fill")
        case .accessoryCircular:
            VStack(spacing: 1) {
                Image(systemName: snapshot.isStale(now: now) ? "clock" : "chart.bar.fill")
                Text(tokens).font(QuotaStyle.number(.headline)).minimumScaleFactor(0.55).lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(period) \(tokens) Token")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("\(period) \(tokens)").font(QuotaStyle.number(.headline))
                Text("\(report?.requests.formatted() ?? "—") 次 · 命中 \(MetricFormatters.formatPercent(report?.cacheHitRate))")
                    .font(.caption)
                WidgetFreshness(snapshot: snapshot, now: now)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        #endif
        case .systemMedium:
            HStack(spacing: 16) {
                UsageNumbers(report: report, period: period)
                WeekBars(snapshot: snapshot)
            }
        case .systemLarge:
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    UsageNumbers(report: report, period: period)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 10) {
                        WidgetFreshness(snapshot: snapshot, now: now)
                        Text("输入 \(MetricFormatters.formatOptionalTokens(report?.inputTokens))")
                        Text("输出 \(MetricFormatters.formatOptionalTokens(report?.outputTokens))")
                    }
                    .font(QuotaStyle.number(.subheadline)).foregroundStyle(.secondary)
                }
                Divider()
                WeekBars(snapshot: snapshot, expanded: true)
            }
        default:
            UsageNumbers(report: report, period: period)
        }
    }
}

private struct UsageNumbers: View {
    let report: CompanionUsageSummary?
    var period = "今日"

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("\(period) Token", systemImage: "chart.bar.fill")
                .labelStyle(.titleAndIcon).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(MetricFormatters.formatOptionalTokens(report?.totalTokens))
                .font(QuotaStyle.number(.largeTitle))
                .contentTransition(.numericText())
            Spacer(minLength: 2)
            LabeledContent("请求", value: report?.requests.formatted() ?? "—")
            LabeledContent("命中", value: MetricFormatters.formatPercent(report?.cacheHitRate))
        }
        .font(QuotaStyle.number(.caption))
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WeekBars: View {
    let snapshot: CompanionSnapshot
    var expanded = false

    var body: some View {
        let summary = snapshot.usage(for: .sevenDays)
        let days = CompanionActivity(
            points: summary?.daily ?? [], range: .sevenDays, asOf: snapshot.generatedAt,
            timeZone: TimeZone(identifier: snapshot.timeZoneIdentifier) ?? .gmt
        ).days
        let peak = max(1, days.map(\.total).max() ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text("近 7 天").foregroundStyle(.secondary)
                Spacer(minLength: 1)
                Text(MetricFormatters.formatOptionalTokens(summary?.totalTokens))
                    .fontWeight(.semibold)
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if summary?.daily.isEmpty != false {
                Text("暂无趋势").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .bottom, spacing: expanded ? 7 : 4) {
                    ForEach(days, id: \.date) { day in
                        VStack(spacing: 4) {
                            if expanded {
                                Text(MetricFormatters.formatTokens(day.total))
                                    .font(QuotaStyle.number(.caption2))
                                    .minimumScaleFactor(0.55).lineLimit(1)
                            }
                            GeometryReader { proxy in
                                let height = proxy.size.height / CGFloat(peak)
                                VStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    Color.secondary.frame(height: CGFloat(day.families[.other, default: 0]) * height)
                                    CompanionModelFamily.gemini.color.frame(height: CGFloat(day.families[.gemini, default: 0]) * height)
                                    CompanionModelFamily.gpt.color.frame(height: CGFloat(day.families[.gpt, default: 0]) * height)
                                    CompanionModelFamily.claude.color.frame(height: CGFloat(day.families[.claude, default: 0]) * height)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 4))
                            }
                            Text(String(CompanionActivity.calendar.component(.day, from: day.date)))
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(day.date.formatted(.iso8601.year().month().day()))，\(MetricFormatters.formatTokens(day.total)) Token")
                    }
                }
            }
            if expanded {
                HStack {
                    ForEach(CompanionModelFamily.ringFamilies + [.other], id: \.self) { family in
                        Circle().fill(family.color).frame(width: 6, height: 6)
                        Text(family.displayName).font(.caption).foregroundStyle(.secondary)
                        if family != .other { Spacer(minLength: 1) }
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
