import QuotaDesign
import QuotaShared
import SwiftUI

struct WatchDashboard: View {
    let summary: WatchSummary?

    var body: some View {
        if let summary {
            TimelineView(.everyMinute) { context in
                WatchReadings(summary: summary, now: context.date)
            }
        } else {
            NavigationStack {
                ScrollView {
                    VStack(spacing: QuotaStyle.small) {
                        Image(systemName: "iphone.and.arrow.forward")
                            .font(.title2)
                            .foregroundStyle(.blue)
                            .accessibilityHidden(true)
                        Text("watch.empty.title").font(.headline)
                        Text("watch.empty.subtitle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                }
                .defaultScrollAnchor(.center, for: .alignment)
                .navigationTitle("watch.app.title")
            }
        }
    }
}

private enum WatchPage: Hashable {
    case quota, usage, models

    var title: LocalizedStringKey {
        switch self {
        case .quota: "watch.quota.title"
        case .usage: "watch.usage.title"
        case .models: "watch.models.title"
        }
    }
}

private enum WatchDetail: Hashable {
    case windows(CompanionModelFamily)
    case tokens, models, families

    func isAvailable(in summary: WatchSummary) -> Bool {
        switch self {
        case .windows(let family):
            summary.rings.first { $0.family == family }?.dualLayerRemaining != nil
        case .tokens:
            summary.inputTokens != nil || summary.outputTokens != nil
        case .models:
            summary.topModels?.isEmpty == false
        case .families:
            summary.families?.isEmpty == false
        }
    }
}

private struct WatchReadings: View {
    let summary: WatchSummary
    let now: Date
    #if DEBUG && targetEnvironment(simulator)
    @State private var page: WatchPage = {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("--demo-data"), let flag = args.firstIndex(of: "--tab"),
              args.indices.contains(flag + 1) else { return .quota }
        switch args[flag + 1] {
        case "models": return .models
        case "usage": return .usage
        default: return .quota
        }
    }()
    #else
    @State private var page = WatchPage.quota
    #endif
    @State private var path: [WatchDetail] = []
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack(path: $path) {
            TabView(selection: $page) {
                quota.tag(WatchPage.quota)
                usage.tag(WatchPage.usage)
                models.tag(WatchPage.models)
            }
            .tabViewStyle(.verticalPage)
            .navigationTitle(Text(page.title))
            .navigationDestination(for: WatchDetail.self) { detail in
                switch detail {
                case .windows(let family):
                    windows(for: family)
                case .tokens:
                    tokenDetails
                case .models:
                    modelList
                case .families:
                    familyList
                }
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onAppear {
            if summary.isExample, ProcessInfo.processInfo.arguments.contains("--preview-family"),
               WatchDetail.families.isAvailable(in: summary) {
                path = [.families]
            }
        }
        #endif
        .onChange(of: summary) { previous, incoming in
            if previous.isExample != incoming.isExample || path.last?.isAvailable(in: incoming) == false {
                path.removeAll()
            }
        }
        .monospacedDigit()
    }

    private var quotaDate: Date { summary.quotaUpdatedAt ?? summary.generatedAt }
    private var usageDate: Date { summary.usageUpdatedAt ?? summary.generatedAt }
    private var usageStale: Bool { now.timeIntervalSince(usageDate) >= CompanionSnapshot.staleAge }

    private var usageDay: String {
        if summary.isToday(at: now) {
            return AppLocalization.string("watch.day.today", bundle: .main, locale: locale)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: summary.timeZoneIdentifier) ?? .gmt
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated).day()
        if !calendar.isDate(summary.generatedAt, equalTo: now, toGranularity: .year) {
            style = style.year()
        }
        return summary.generatedAt.formatted(style)
    }

    private var tokenTitle: String {
        if summary.isToday(at: now) {
            return AppLocalization.string("watch.tokens.today", bundle: .main, locale: locale)
        }
        return AppLocalization.format("watch.tokens.dated", bundle: .main, locale: locale, usageDay)
    }

    private var quota: some View {
        let hasWindows = summary.rings.contains { $0.dualLayerRemaining != nil }
        let stale = now.timeIntervalSince(quotaDate) >= CompanionSnapshot.staleAge
        return ScrollView {
            VStack(spacing: 4) {
                if summary.rings.isEmpty {
                    emptyMessage("watch.quota.empty")
                    freshness(summary.generatedAt)
                } else {
                    if stale { quotaStatus }
                    ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                        let ring = summary.rings.first { $0.family == family }
                        let reading = WatchGauge(
                            title: family.displayName(locale: locale),
                            family: family,
                            fraction: ring?.remainingFraction,
                            alert: ring?.alertLevel ?? .none,
                            stale: stale,
                            window: QuotaInstrument.windowLabel(
                                fraction: ring?.remainingFraction, fiveHourFraction: ring?.fiveHourRemaining,
                                weeklyFraction: ring?.weeklyRemaining, locale: locale
                            )
                        )
                        if ring?.dualLayerRemaining != nil {
                            NavigationLink(value: WatchDetail.windows(family)) {
                                HStack(spacing: 2) {
                                    reading
                                    disclosure.frame(width: 9)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            reading.padding(.trailing, hasWindows ? 11 : 0)
                        }
                    }
                    if !stale { quotaStatus }
                }
            }
            .padding(.trailing, 10)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private var quotaStatus: some View {
        let scope = Text("watch.quota.scope")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                scope.fixedSize()
                freshness(quotaDate).fixedSize()
            }
            HStack(spacing: 6) {
                Text("watch.quota.scope.short").fixedSize().accessibilityLabel(scope)
                freshness(quotaDate).fixedSize()
            }
            VStack(spacing: 2) {
                freshness(quotaDate)
                scope
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private var disclosure: some View {
        Image(systemName: "chevron.forward")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private func windows(for family: CompanionModelFamily) -> some View {
        let pair = summary.rings.first { $0.family == family }?.dualLayerRemaining
        let stale = now.timeIntervalSince(quotaDate) >= CompanionSnapshot.staleAge
        return ScrollView {
            VStack(spacing: QuotaStyle.small) {
                Text("watch.quota.title").font(.footnote.weight(.medium)).accessibilityAddTraits(.isHeader)
                ForEach([CompanionWindowKind.fiveHour, .weekly], id: \.self) { kind in
                    WatchGauge(
                        title: kind.localizedLabel(fallback: "", locale: locale),
                        family: family,
                        fraction: kind == .fiveHour ? pair?.fiveHour : pair?.weekly,
                        alert: .none,
                        stale: stale
                    )
                }
                freshness(quotaDate)
            }
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .navigationTitle(Text(family.displayName(locale: locale)))
    }

    private var usage: some View {
        let hasDetails = WatchDetail.tokens.isAvailable(in: summary)
        let hasMetrics = summary.todayTokens != nil || summary.completeRequests != nil || summary.cacheHitRate != nil
            || summary.estimatedCostUsd != nil || hasDetails
        return ScrollView {
            VStack(spacing: 4) {
                if hasMetrics {
                    if hasDetails {
                        NavigationLink(value: WatchDetail.tokens) {
                            tokenHeadline(linked: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("watch.tokens.details"))
                    } else {
                        tokenHeadline(linked: false)
                    }
                    metric("watch.metrics.requests", summary.completeRequests.map { MetricFormatters.formatTokensExact(Int64($0)) })
                    metric("watch.metrics.cache_hit", summary.cacheHitRate.map { MetricFormatters.formatPercent($0) })
                    metric("watch.metrics.api_estimate", summary.estimatedCostUsd.map { MetricFormatters.formatEstimatedCostUsd($0) })
                    if !usageStale { freshness(usageDate) }
                } else {
                    emptyMessage("watch.usage.empty")
                    freshness(summary.generatedAt)
                }
            }
            .padding(.horizontal, 10)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private func usageHeading(linked: Bool) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(verbatim: tokenTitle)
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if linked { disclosure }
            }
            .foregroundStyle(.secondary)
            if usageStale { freshness(usageDate) }
        }
    }

    private func tokenHeadline(linked: Bool) -> some View {
        VStack(spacing: 0) {
            usageHeading(linked: linked)
            WatchTokens(count: summary.todayTokens)
                .font(QuotaStyle.number(.title))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : QuotaStyle.transition, value: summary.todayTokens)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var tokenDetails: some View {
        ScrollView {
            VStack(spacing: QuotaStyle.small) {
                tokenHeadline(linked: false)
                metric("watch.metrics.input", summary.inputTokens.map(MetricFormatters.formatTokens))
                metric("watch.metrics.output", summary.outputTokens.map(MetricFormatters.formatTokens))
                if !usageStale { freshness(usageDate) }
            }
            .padding(.top, 6)
            .padding(.horizontal, 6)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .navigationTitle("watch.tokens.details")
    }

    private func metric(_ label: LocalizedStringKey, _ value: String?) -> some View {
        WatchPair {
            Text(label).font(.footnote).foregroundStyle(.secondary)
        } value: {
            Text(value ?? "—")
                .font(QuotaStyle.number(.body))
                .accessibilityLabel(value.map { Text(verbatim: $0) } ?? Text("watch.accessibility.unavailable"))
        }
        .accessibilityElement(children: .combine)
    }

    private var models: some View {
        let hasFamilies = WatchDetail.families.isAvailable(in: summary)
        let hasModels = WatchDetail.models.isAvailable(in: summary)
        return ScrollView {
            VStack(spacing: 4) {
                if let rows = summary.topModels, !rows.isEmpty {
                    NavigationLink(value: WatchDetail.models) {
                        VStack(spacing: 5) {
                            usageHeading(linked: true)
                            ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { _, model in
                                WatchModelRow(model: model, detailed: false)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("watch.models.details"))
                } else {
                    if hasFamilies {
                        usageHeading(linked: false)
                    }
                    emptyMessage("watch.models.empty")
                }
                if hasFamilies {
                    NavigationLink(value: WatchDetail.families) {
                        HStack(spacing: 5) {
                            Text("watch.models.by_family")
                                .font(.footnote.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            disclosure
                        }
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(.quaternary, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("watch.models.by_family"))
                }
                if !usageStale || (!hasModels && !hasFamilies) {
                    freshness(usageDate)
                }
            }
            .padding(.horizontal, 9)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private var modelList: some View {
        List {
            Section {
                if let rows = summary.topModels, !rows.isEmpty {
                    ForEach(Array(rows.prefix(CompanionModelRanking.visibleCount).enumerated()), id: \.offset) { _, model in
                        WatchModelRow(model: model, detailed: true)
                    }
                    if let count = summary.remainingModelCount, count > 0 {
                        WatchPair {
                            Text(LocalizedStringResource("watch.models.remaining", defaultValue: "\(count) More Models", locale: locale))
                        } value: {
                            WatchTokens(count: summary.remainingModelTokens)
                                .font(QuotaStyle.number(.body))
                        }
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    emptyMessage("watch.models.empty")
                }
            } header: {
                datedHeader(tokenTitle)
            }
        }
        .navigationTitle("watch.models.title")
    }

    private var familyList: some View {
        ScrollView {
            if let families = summary.families, !families.isEmpty {
                VStack(spacing: 4) {
                    datedHeader(usageDay)
                    FamilyUsageBreakdown(totals: families)
                }
                .padding(.top, 4)
            }
        }
        .navigationTitle("watch.models.by_family")
    }

    private func datedHeader(_ title: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                Text(verbatim: title).fixedSize()
                freshness(usageDate).fixedSize()
            }
            VStack(spacing: 2) {
                Text(verbatim: title)
                freshness(usageDate)
            }
        }
        .font(.caption2.weight(.medium))
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func emptyMessage(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.body.weight(.medium))
            .multilineTextAlignment(.center)
    }

    private func freshness(_ date: Date) -> some View {
        let stale = now.timeIntervalSince(date) >= CompanionSnapshot.staleAge
        let age = MetricFormatters.formatRelativeAge(since: date, now: now, locale: locale)
        return HStack(spacing: 4) {
            if summary.isExample {
                Text("watch.sample.title").fontWeight(.semibold).foregroundStyle(.primary)
            }
            Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
                .accessibilityLabel(stale ? Text("watch.accessibility.stale") : Text("watch.accessibility.updated"))
            Text(age)
        }
        .font(.caption2)
        .foregroundStyle(stale ? Color.orange : Color.secondary)
        .accessibilityElement(children: .combine)
    }
}

private struct WatchGauge: View {
    let title: String
    let family: CompanionModelFamily
    let fraction: Double?
    let alert: CompanionAlertLevel
    let stale: Bool
    var window: String? = nil
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let percent = MetricFormatters.formatPercent(fraction)
        let number = Text(percent)
            .font(QuotaStyle.number(.headline))
            .accessibilityLabel(fraction == nil
                ? Text("watch.accessibility.unavailable")
                : Text(AppLocalization.format("watch.accessibility.remaining", bundle: .main, locale: locale, percent)))
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                name.fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    warning
                    VStack(alignment: .trailing, spacing: 0) {
                        number
                        period
                    }
                }
                .fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    name
                    warning
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    number
                    period
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        HStack(spacing: 4) {
            QuotaDial(fraction: fraction, tint: family.color)
                .frame(width: 20, height: 20)
                .opacity(stale ? 0.45 : 1)
                .animation(reduceMotion ? nil : QuotaStyle.transition, value: fraction)
            Text(title).font(.body.weight(.medium))
        }
    }

    @ViewBuilder
    private var warning: some View {
        if let symbol = alert.symbolName {
            Image(systemName: symbol)
                .font(.caption2)
                .foregroundStyle(alert.color ?? .primary)
                .accessibilityLabel(Text("watch.accessibility.low_quota"))
        }
    }

    @ViewBuilder
    private var period: some View {
        if let window {
            Text(verbatim: window)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }
}

private struct WatchModelRow: View {
    let model: WatchModelUsage
    let detailed: Bool
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            ModelBrandMark(model.family, size: 14)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            VStack(alignment: .leading, spacing: 2) {
                if detailed {
                    name
                    if model.completeRequests == nil {
                        tokens
                    } else {
                        WatchPair {
                            tokens
                        } value: {
                            Text(LocalizedStringResource("watch.models.requests", defaultValue: "\(model.requests) requests", locale: locale))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if size >= .xxLarge {
                    name
                    tokens
                } else {
                    HStack(spacing: 4) {
                        name.lineLimit(2)
                        Spacer(minLength: 0)
                        tokens.fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        Text(verbatim: model.displayName)
            .font(.footnote.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var tokens: some View {
        WatchTokens(count: model.totalTokens)
            .font(QuotaStyle.number(.footnote))
    }
}

private struct WatchTokens: View {
    let count: Int64?
    @Environment(\.locale) private var locale

    var body: some View {
        if let count {
            Text(MetricFormatters.formatTokens(count))
                .accessibilityLabel(AppLocalization.format(
                    "watch.accessibility.tokens", bundle: .main, locale: locale, MetricFormatters.formatTokensExact(count)
                ))
        } else {
            Text(verbatim: "—").accessibilityLabel(Text("watch.accessibility.unavailable"))
        }
    }
}

private struct WatchPair<Label: View, Value: View>: View {
    @ViewBuilder let label: Label
    @ViewBuilder let value: Value

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                label.fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                value.fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                value
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
