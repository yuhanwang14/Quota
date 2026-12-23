import QuotaDesign
import QuotaShared
import SwiftUI
import WidgetKit

struct FamilyDashboard: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        let isStale = snapshot.isQuotaStale(now: now)
        if snapshot.lowestRing == nil {
            MissingQuotaView(isStale: isStale)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            instruments(isStale: isStale)
        }
    }

    private func instruments(isStale: Bool) -> some View {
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
                    WidgetInstrument(
                        family: family, fraction: ring?.remainingFraction, dual: ring?.dualLayerRemaining,
                        isStale: isStale, alert: ring?.alertLevel ?? .none
                    )
                }
            }
            .frame(maxHeight: 92)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .opacity(isStale ? 0.8 : 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

struct DashboardWidget: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        let isUsageStale = snapshot.isGlanceUsageStale(at: now)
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
        let isStale = snapshot.isGlanceUsageStale(at: now)
        let staleSince = snapshot.usageFreshnessDate
        #if os(iOS)
        let reading = WidgetAccessibility(locale: locale).usage(report?.totalTokens, weekly: weekly, isStale: isStale)
        #endif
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
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(reading)
        case .accessoryCircular:
            VStack(spacing: 1) {
                HStack(spacing: 2) {
                    if isStale { Image(systemName: "clock.fill") }
                    Text(weekly ? "widget.usage.period.weekly_circle" : "widget.usage.period.today_short")
                }
                .font(.caption2.weight(.medium))
                .minimumScaleFactor(0.75)
                Text(tokens)
                    .font(QuotaStyle.number(.headline))
                    .minimumScaleFactor(0.5)
            }
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(.horizontal, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(reading)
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
                .accessibilityLabel(reading)
                let hit = MetricFormatters.formatPercent(report?.cacheHitRate)
                if let reqs = report?.completeRequests {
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
                } else if report?.cacheHitRate != nil {
                    Text(AppLocalization.format("widget.usage.hit_only", bundle: .main, locale: locale, hit))
                        .font(.caption)
                }
                if isStale {
                    StaleAgeLabel(since: staleSince, now: now)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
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
                    UsageNumbers(report: report, weekly: weekly, isStale: isStale, expanded: true)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 10) {
                        if isStale {
                            StaleAgeLabel(since: staleSince, now: now)
                        }
                        if let report {
                            Text(AppLocalization.format("widget.usage.input", bundle: .main, locale: locale, MetricFormatters.formatTokens(report.inputTokens)))
                            Text(AppLocalization.format("widget.usage.output", bundle: .main, locale: locale, MetricFormatters.formatTokens(report.outputTokens)))
                        }
                    }
                    .font(QuotaStyle.number(.subheadline)).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
        let isStale = snapshot.isGlanceUsageStale(at: now)
        let days = snapshot.glanceDays(at: now)
        let peak = max(1, days.compactMap(\.total).max() ?? 0)
        VStack(alignment: .leading, spacing: 6) {
            UsageHeadline(
                report: report, weekly: weekly, isStale: isStale,
                staleSince: isStale ? snapshot.usageFreshnessDate : nil, now: now, small: true
            )
            .layoutPriority(1)
            if days.contains(where: { $0.total != nil }) {
                ViewThatFits(in: .vertical) {
                    VStack(spacing: 6) {
                        bars(days, peak: peak, isStale: isStale)
                        UsageFooter(report: report)
                    }
                    bars(days, peak: peak, isStale: isStale)
                    Color.clear.frame(height: 0)
                }
            } else if report != nil {
                UsageFooter(report: report)
            } else {
                MissingUsageView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func bars(_ days: [GlanceDay], peak: Int64, isStale: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(days) { day in
                StackedDayBar(
                    day: day, peak: peak, isToday: day.date == days.last?.date,
                    weekly: weekly, cornerRadius: 3
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WidgetAccessibility(locale: locale).day(day))
            }
        }
        .frame(minHeight: 26, maxHeight: .infinity)
        .opacity(isStale ? 0.8 : 1)
    }
}

struct StaleAgeLabel: View {
    let since: Date
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        let age = MetricFormatters.formatRelativeAge(since: since, now: now, locale: locale)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 3) {
                Image(systemName: "clock.fill")
                Text(age)
            }
            Image(systemName: "clock.fill")
        }
        .font(.caption2.weight(.medium))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("widget.usage.accessibility.stale", bundle: .main, locale: locale, age))
    }
}

private struct MissingUsageView: View {
    var body: some View {
        Text("widget.usage.no_daily_data")
            .font(.caption)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(.secondary)
            .minimumScaleFactor(0.7)
            .lineLimit(2)
    }
}

private struct UsageFooter: View {
    let report: CompanionUsageSummary?
    @Environment(\.locale) private var locale

    var body: some View {
        if let report, let count = report.completeRequests {
            let requests = count.formatted(.number.locale(locale))
            let hit = MetricFormatters.formatPercent(report.cacheHitRate)
            ViewThatFits {
                row(requests: requests, hit: hit, compact: false)
                row(requests: requests, hit: hit, compact: true)
                VStack(alignment: .leading, spacing: 2) {
                    metric("widget.usage.footer.requests", requests)
                    metric("widget.usage.footer.hit", hit)
                }
                metric("widget.usage.footer.requests_compact", requests)
                Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            }
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let hit = report?.cacheHitRate {
            metric("widget.usage.footer.hit", MetricFormatters.formatPercent(hit))
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
    }

    private func row(requests: String, hit: String, compact: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            metric(compact ? "widget.usage.footer.requests_compact" : "widget.usage.footer.requests", requests)
            Spacer(minLength: 2)
            metric("widget.usage.footer.hit", hit)
        }
    }

    private func metric(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(QuotaStyle.number(.caption))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct UsageHeadline: View {
    let report: CompanionUsageSummary?
    let weekly: Bool
    let isStale: Bool
    let staleSince: Date?
    let now: Date
    var small = false
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 2 : 5) {
            HStack(spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    Text(weekly ? "widget.usage.tokens_title.weekly" : "widget.usage.tokens_title.today")
                    Text(weekly ? "widget.usage.period.weekly_short" : "widget.usage.period.today_short")
                }
                .font((small ? Font.caption : .subheadline).weight(.medium))
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.65)
                .layoutPriority(1)
                if let staleSince {
                    Spacer(minLength: 0)
                    StaleAgeLabel(since: staleSince, now: now)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            Text(MetricFormatters.formatOptionalTokens(report?.totalTokens))
                .font(QuotaStyle.number(small ? .title : .largeTitle))
                .lineLimit(1)
                .minimumScaleFactor(0.35)
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetAccessibility(locale: locale).usage(report?.totalTokens, weekly: weekly, isStale: isStale))
    }
}

private struct UsageNumbers: View {
    let report: CompanionUsageSummary?
    var weekly = false
    var isStale = false
    var staleSince: Date? = nil
    var now: Date = .now
    var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            UsageHeadline(report: report, weekly: weekly, isStale: isStale, staleSince: staleSince, now: now)
                .layoutPriority(1)
            Spacer(minLength: 2)
            UsageFooter(report: report)
                .fixedSize(horizontal: false, vertical: expanded)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WeekBars: View {
    let snapshot: CompanionSnapshot
    let now: Date
    var weekly = false
    @Environment(\.widgetRenderingMode) private var renderingMode
    var expanded = false
    var isStale = false
    @Environment(\.locale) private var locale

    var body: some View {
        let summary = snapshot.sevenDaySummary(at: now)
        let days = snapshot.glanceDays(at: now)
        let peak = max(1, days.compactMap(\.total).max() ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                if weekly {
                    Text("widget.usage.daily").foregroundStyle(.secondary)
                } else {
                    Text("widget.usage.period.weekly").foregroundStyle(.secondary)
                    Spacer(minLength: 1)
                    Text(MetricFormatters.formatOptionalTokens(summary?.totalTokens))
                        .fontWeight(.semibold)
                        .accessibilityLabel(WidgetAccessibility(locale: locale).usage(summary?.totalTokens, weekly: true, isStale: isStale))
                }
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if days.contains(where: { $0.total != nil }) {
                chart(days, peak: peak)
            } else {
                MissingUsageView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if expanded, renderingMode == .fullColor {
                let present = CompanionModelFamily.allCases.filter { family in
                    days.contains { $0.families[family, default: 0] > 0 }
                }
                if !present.isEmpty {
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
        }
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func chart(_ days: [GlanceDay], peak: Int64) -> some View {
        HStack(alignment: .bottom, spacing: expanded ? 7 : 4) {
            ForEach(days) { day in
                VStack(spacing: 4) {
                    if expanded {
                        Text(MetricFormatters.formatOptionalTokens(day.total))
                            .font(QuotaStyle.number(.caption2))
                            .minimumScaleFactor(0.55)
                            .lineLimit(1)
                    }
                    StackedDayBar(
                        day: day,
                        peak: peak,
                        isToday: day.date == days.last?.date,
                        weekly: weekly,
                        cornerRadius: expanded ? 4 : 3, showsValue: expanded
                    )
                    Text(String(CompanionActivity.calendar.component(.day, from: day.date)))
                        .font(.caption2)
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WidgetAccessibility(locale: locale).day(day))
            }
        }
        .opacity(isStale ? 0.8 : 1)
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
    let day: GlanceDay
    let peak: Int64
    let isToday: Bool
    let weekly: Bool
    let cornerRadius: CGFloat
    var showsValue = false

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
                    if day.total == nil {
                        if !showsValue {
                            Image(systemName: "minus")
                                .font(.caption2.weight(.semibold))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else if renderingMode == .fullColor, !day.families.isEmpty {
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
                            if let total = day.total, total > 0 {
                                Color.primary.frame(height: CGFloat(total) * unit)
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
