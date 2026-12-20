import QuotaDesign
import QuotaShared
import SwiftUI
import WidgetKit

struct FamilyDashboard: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        let isStale = snapshot.isQuotaStale(now: now)
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Text("widget.quota.remaining_title")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                WidgetFreshness(snapshot: snapshot, now: now)
            }
            HStack(spacing: 12) {
                ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                    let ring = snapshot.ring(for: family)
                    let dual = ring?.dualLayerRemaining
                    QuotaInstrument(
                        family: family,
                        fraction: ring?.remainingFraction,
                        fiveHourFraction: dual?.fiveHour,
                        weeklyFraction: dual?.weekly,
                        alert: ring?.alertLevel ?? .none,
                        compact: true
                    )
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: 92)
            .opacity(isStale ? 0.6 : 1)
        }
    }
}

struct DashboardWidget: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        let isUsageStale = snapshot.isUsageStale(now: now)
        VStack(spacing: 12) {
            Link(destination: GlanceDestination.quota.url) {
                FamilyDashboard(snapshot: snapshot, now: now)
            }
            Divider()
            Link(destination: GlanceDestination.usage.url) {
                HStack(spacing: 16) {
                    UsageNumbers(
                        report: snapshot.currentDay(at: now),
                        isStale: isUsageStale,
                        staleSince: isUsageStale ? snapshot.usageFreshnessDate : nil,
                        now: now
                    )
                    WeekBars(snapshot: snapshot, now: now, isStale: isUsageStale)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.locale) private var locale
    let snapshot: CompanionSnapshot
    let now: Date

    var weekly = false

    var body: some View {
        let report = weekly ? snapshot.sevenDaySummary(at: now) : snapshot.currentDay(at: now)
        let tokens = MetricFormatters.formatOptionalTokens(report?.totalTokens)
        let isStale = snapshot.isUsageStale(now: now)
        let staleSince = snapshot.usageFreshnessDate
        switch family {
        #if os(iOS)
        case .accessoryInline:
            ViewThatFits {
                Label(
                    AppLocalization.format(
                        weekly
                            ? (report?.totalTokens == 1 ? "widget.usage.inline.weekly.one" : "widget.usage.inline.weekly")
                            : (report?.totalTokens == 1 ? "widget.usage.inline.today.one" : "widget.usage.inline.today"),
                        bundle: .main,
                        locale: locale,
                        tokens
                    ),
                    systemImage: isStale ? "clock" : "chart.bar.fill"
                )
                Label(
                    AppLocalization.format(
                        weekly ? "widget.usage.inline.weekly_compact" : "widget.usage.inline.today_compact",
                        bundle: .main,
                        locale: locale,
                        tokens
                    ),
                    systemImage: isStale ? "clock" : "chart.bar.fill"
                )
            }
        case .accessoryCircular:
            VStack(spacing: 1) {
                Image(systemName: isStale ? "clock" : "chart.bar.fill")
                Text(tokens).font(QuotaStyle.number(.headline)).minimumScaleFactor(0.55).lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                AppLocalization.format(
                    weekly
                        ? (report?.totalTokens == 1 ? "widget.usage.accessibility.weekly.one" : "widget.usage.accessibility.weekly")
                        : (report?.totalTokens == 1 ? "widget.usage.accessibility.today.one" : "widget.usage.accessibility.today"),
                    bundle: .main,
                    locale: locale,
                    tokens
                )
            )
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    AppLocalization.format(
                        weekly ? "widget.usage.rectangular.weekly" : "widget.usage.rectangular.today",
                        bundle: .main,
                        locale: locale,
                        tokens
                    )
                )
                .font(QuotaStyle.number(.headline))
                let hit = MetricFormatters.formatPercent(report?.cacheHitRate)
                if let reqs = report?.requests {
                    let reqText = AppLocalization.string(
                        LocalizedStringResource("widget.usage.rectangular.requests", defaultValue: "\(reqs) requests"),
                        locale: locale
                    )
                    ViewThatFits(in: .horizontal) {
                        Text(
                            AppLocalization.format(
                                "widget.usage.rectangular.meta_full",
                                bundle: .main,
                                locale: locale,
                                reqText,
                                hit
                            )
                        )
                        Text(
                            AppLocalization.format(
                                "widget.usage.rectangular.meta_compact",
                                bundle: .main,
                                locale: locale,
                                reqs.formatted(.number.locale(locale)),
                                hit
                            )
                        )
                    }
                    .font(.caption)
                } else {
                    Text(AppLocalization.format("widget.usage.rectangular.meta_empty", bundle: .main, locale: locale, hit))
                        .font(.caption)
                }
                if isStale {
                    StaleAgeLabel(since: staleSince, now: now)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        #endif
        case .systemMedium:
            HStack(spacing: 16) {
                UsageNumbers(
                    report: report,
                    weekly: weekly,
                    isStale: isStale,
                    staleSince: isStale ? staleSince : nil,
                    now: now
                )
                WeekBars(snapshot: snapshot, now: now, weekly: weekly, isStale: isStale)
            }
        case .systemLarge:
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    UsageNumbers(report: report, weekly: weekly, isStale: isStale)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 10) {
                        if isStale {
                            StaleAgeLabel(since: staleSince, now: now)
                        }
                        Text(AppLocalization.format("widget.usage.input", bundle: .main, locale: locale, MetricFormatters.formatOptionalTokens(report?.inputTokens)))
                        Text(AppLocalization.format("widget.usage.output", bundle: .main, locale: locale, MetricFormatters.formatOptionalTokens(report?.outputTokens)))
                    }
                    .font(QuotaStyle.number(.subheadline)).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Divider()
                WeekBars(snapshot: snapshot, now: now, weekly: weekly, expanded: true, isStale: isStale)
            }
        default:
            SmallUsageView(snapshot: snapshot, report: report, now: now, weekly: weekly)
        }
    }
}

private struct SmallUsageView: View {
    let snapshot: CompanionSnapshot
    let report: CompanionUsageSummary?
    let now: Date
    let weekly: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        let isStale = snapshot.isUsageStale(now: now)
        let summary = snapshot.sevenDaySummary(at: now)
        let days = CompanionActivity.sevenDayBuckets(for: snapshot, now: now)
        let peak = max(1, days.map(\.total).max() ?? 0)
        VStack(alignment: .leading, spacing: QuotaStyle.small) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        Text(weekly ? LocalizedStringKey("widget.usage.tokens_title.weekly") : LocalizedStringKey("widget.usage.tokens_title.today"))
                        Text(weekly ? LocalizedStringKey("widget.usage.period.weekly_short") : LocalizedStringKey("widget.usage.period.today_short"))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    if isStale {
                        StaleAgeLabel(since: snapshot.usageFreshnessDate, now: now)
                    }
                }
                Text(MetricFormatters.formatOptionalTokens(report?.totalTokens))
                    .font(QuotaStyle.number(.title))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .opacity(isStale ? 0.6 : 1)
            }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days, id: \.date) { day in
                    StackedDayBar(
                        day: day,
                        peak: peak,
                        isToday: day.date == days.last?.date,
                        weekly: weekly,
                        cornerRadius: 3
                    )
                }
            }
            .frame(minHeight: 40, maxHeight: .infinity)
            .opacity(isStale ? 0.6 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                AppLocalization.format(
                    summary?.totalTokens == 1 ? "widget.usage.accessibility.weekly.one" : "widget.usage.accessibility.weekly",
                    bundle: .main,
                    locale: locale,
                    MetricFormatters.formatOptionalTokens(summary?.totalTokens)
                )
            )
            UsageFooter(report: report)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct StaleAgeLabel: View {
    private enum AgeSource {
        case text(String)
        case date(since: Date, now: Date)
    }

    private let source: AgeSource
    var iconColor: Color? = nil
    var textColor: Color = .secondary
    @Environment(\.locale) private var locale

    init(age: String, iconColor: Color? = nil, textColor: Color = .secondary) {
        self.source = .text(age)
        self.iconColor = iconColor
        self.textColor = textColor
    }

    init(since: Date, now: Date, iconColor: Color? = nil, textColor: Color = .secondary) {
        self.source = .date(since: since, now: now)
        self.iconColor = iconColor
        self.textColor = textColor
    }

    var body: some View {
        let age = switch source {
        case .text(let value):
            value
        case .date(let since, let now):
            MetricFormatters.formatRelativeAge(since: since, now: now, locale: locale)
        }
        HStack(spacing: 3) {
            Image(systemName: "clock.fill")
                .foregroundStyle(iconColor ?? textColor)
            Text(age)
                .foregroundStyle(textColor)
        }
        .font(.caption2)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("widget.usage.accessibility.stale", bundle: .main, locale: locale, age))
    }
}

private struct UsageFooter: View {
    let report: CompanionUsageSummary?
    @Environment(\.locale) private var locale

    var body: some View {
        ViewThatFits(in: .horizontal) {
            footerRow(requestsKey: "widget.usage.footer.requests")
            footerRow(requestsKey: "widget.usage.footer.requests_compact")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func footerRow(requestsKey: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            metric(label: requestsKey, value: report?.requests.formatted(.number.locale(locale)) ?? "—")
            Spacer(minLength: 4)
            metric(label: "widget.usage.footer.hit", value: MetricFormatters.formatPercent(report?.cacheHitRate))
        }
    }

    private func metric(label: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
            Text(value)
                .font(QuotaStyle.number(.caption))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct UsageNumbers: View {
    let report: CompanionUsageSummary?
    var weekly = false
    var isStale = false
    var staleSince: Date? = nil
    var now: Date = .now

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(weekly ? LocalizedStringKey("widget.usage.tokens_title.weekly") : LocalizedStringKey("widget.usage.tokens_title.today"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                if let staleSince {
                    Spacer(minLength: 4)
                    StaleAgeLabel(since: staleSince, now: now)
                }
            }
            Text(MetricFormatters.formatOptionalTokens(report?.totalTokens))
                .font(QuotaStyle.number(.largeTitle))
                .contentTransition(.numericText())
                .opacity(isStale ? 0.6 : 1)
            Spacer(minLength: 2)
            UsageFooter(report: report)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WeekBars: View {
    let snapshot: CompanionSnapshot
    let now: Date
    var weekly = false
    var expanded = false
    var isStale = false
    @Environment(\.locale) private var locale

    var body: some View {
        let summary = snapshot.sevenDaySummary(at: now)
        let days = CompanionActivity.sevenDayBuckets(for: snapshot, now: now)
        let peak = max(1, days.map(\.total).max() ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text("widget.usage.period.weekly").foregroundStyle(.secondary)
                Spacer(minLength: 1)
                Text(MetricFormatters.formatOptionalTokens(summary?.totalTokens))
                    .fontWeight(.semibold)
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            HStack(alignment: .bottom, spacing: expanded ? 7 : 4) {
                ForEach(days, id: \.date) { day in
                    VStack(spacing: 4) {
                        if expanded {
                            Text(MetricFormatters.formatTokens(day.total))
                                .font(QuotaStyle.number(.caption2))
                                .minimumScaleFactor(0.55)
                                .lineLimit(1)
                        }
                        StackedDayBar(
                            day: day,
                            peak: peak,
                            isToday: day.date == days.last?.date,
                            weekly: weekly,
                            cornerRadius: expanded ? 4 : 3
                        )
                        Text(String(CompanionActivity.calendar.component(.day, from: day.date)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        AppLocalization.format(
                            day.total == 1 ? "widget.usage.day_accessibility.one" : "widget.usage.day_accessibility",
                            bundle: .main,
                            locale: locale,
                            day.date.formatted(.iso8601.year().month().day()),
                            MetricFormatters.formatTokens(day.total)
                        )
                    )
                }
            }
            .opacity(isStale ? 0.6 : 1)
            if expanded {
                let present = CompanionModelFamily.allCases.filter { family in
                    days.contains { $0.families[family, default: 0] > 0 }
                }
                ViewThatFits(in: .horizontal) {
                    if present.count <= 4 {
                        legend(present, limit: 4, labelled: true)
                    }
                    legend(present, limit: 11, labelled: false)
                    legend(present, limit: 7, labelled: false)
                    legend(present, limit: 4, labelled: false)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func legend(_ families: [CompanionModelFamily], limit: Int, labelled: Bool) -> some View {
        let visible = families.count > limit ? limit - 1 : families.count
        return HStack(spacing: 5) {
            ForEach(families.prefix(visible), id: \.self) { family in
                HStack(spacing: 3) {
                    ModelBrandMark(family, size: 13)
                    if labelled {
                        Text(family.displayName(locale: locale)).font(.caption).foregroundStyle(.secondary)
                    }
                    Capsule().fill(family.color).frame(width: 3, height: 10)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(family.displayName(locale: locale))
            }
            if families.count > visible {
                Text(verbatim: "+\(families.count - visible)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }
}

private struct StackedDayBar: View {
    private static let stackOrder = Array(CompanionModelFamily.allCases.reversed())

    @Environment(\.widgetRenderingMode) private var renderingMode
    let day: CompanionActivity.Bucket
    let peak: Int64
    let isToday: Bool
    let weekly: Bool
    let cornerRadius: CGFloat

    var body: some View {
        let isEmphasized = weekly || isToday
        let trackOpacity = renderingMode == .vibrant ? 0.15 : 0.08
        let trackShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        VStack(spacing: 3) {
            GeometryReader { proxy in
                let unit = max(0, proxy.size.height) / CGFloat(peak)
                ZStack(alignment: .bottom) {
                    trackShape
                        .fill(Color.primary.opacity(trackOpacity))
                    if renderingMode == .fullColor {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            ForEach(Self.stackOrder, id: \.self) { family in
                                let count = day.families[family, default: 0]
                                if count > 0 {
                                    family.color.frame(height: CGFloat(count) * unit)
                                }
                            }
                        }
                        .compositingGroup()
                    } else {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            if day.total > 0 {
                                Color.primary.frame(height: CGFloat(day.total) * unit)
                            }
                        }
                        .widgetAccentable(isEmphasized)
                    }
                }
                .clipShape(trackShape)
                .opacity(isEmphasized ? 1 : 0.55)
            }
            Circle()
                .fill(.primary)
                .frame(width: 3, height: 3)
                .opacity(isToday ? 1 : 0)
        }
        .frame(maxWidth: .infinity)
    }
}

private extension CompanionActivity {
    static func sevenDayBuckets(for snapshot: CompanionSnapshot, now: Date) -> [Bucket] {
        let summary = snapshot.usage(for: .sevenDays)
        return CompanionActivity(
            points: summary?.daily ?? [],
            range: .sevenDays,
            asOf: now,
            timeZone: TimeZone(identifier: snapshot.timeZoneIdentifier) ?? .gmt
        ).days
    }
}
