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

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ActivityTrend(activity: activity, range: range, tokens: summary.totalTokens)
            FamilyUsageCard(summary: summary, range: range)
            Divider()
            let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                let requests = summary.observedRequests
                metric(
                    requests != nil && summary.requestCountIncomplete != false ? "phone.usage.metric.known_requests" : "phone.usage.metric.requests",
                    requests.map { MetricFormatters.formatTokensExact(Int64($0)) } ?? "—"
                )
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
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let totals = summary.familyUsage
        if !totals.isEmpty {
            FamilyUsageBreakdown(totals: totals, selection: selected?.family, showsCardBar: range == .today) {
                selected = $0
            }
            .sensoryFeedback(.selection, trigger: selected?.family) { _, family in family != nil }
            .sheet(item: $selected) { item in
                FamilyUsageDetail(family: item.family, summary: summary)
                    .presentationDetents(size.isAccessibilitySize ? [.large] : [.medium, .large])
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

private struct ActivityTrend: View {
    let activity: CompanionActivity
    let range: CompanionUsageRange
    let tokens: Int64
    @AppStorage("overview.chart.all.calendar") private var showsCalendar = true
    @State private var selected: Date?
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var weekly: Bool { range == .all && !showsCalendar }

    private var buckets: [CompanionActivity.Bucket] {
        weekly ? activity.weeks : activity.days
    }

    private var selectedIndex: Int? {
        guard let selected else { return nil }
        return buckets.firstIndex { $0.date == selected }
    }

    private var total: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(MetricFormatters.formatTokens(tokens))
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : QuotaStyle.transition, value: tokens)
            Text(tokens == 1 ? "phone.usage.tokens_unit.one" : "phone.usage.tokens_unit").font(.headline).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: range == .all ? QuotaStyle.small : QuotaStyle.medium) {
            if range != .today, activity.days.contains(where: \.hasReading) {
                if range == .all {
                    total
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            inspectButton.fixedSize()
                            Spacer()
                            chartPicker.frame(width: 148)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            inspectButton
                            chartPicker
                        }
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            total.fixedSize()
                            Spacer(minLength: 4)
                            inspectButton.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            total
                            inspectButton
                        }
                    }
                }
                if range == .all && showsCalendar {
                    ActivityCalendar(activity: activity, selected: $selected)
                } else {
                    DailyUsageChart(buckets: buckets, weekly: weekly, selected: $selected)
                }
                if let index = selectedIndex {
                    let bucket = buckets[index]
                    VStack(spacing: 12) {
                        controls(index, bucket: bucket)
                        if bucket.hasReading && bucket.total > 0 {
                            families(in: bucket)
                        }
                    }
                    .padding(12)
                    .background(.quaternary.opacity(0.55), in: .rect(cornerRadius: QuotaStyle.compactRadius))
                    Divider()
                    Text(totalsTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                }
            } else {
                total
            }
        }
        .onChange(of: range) { selected = nil }
        .onChange(of: showsCalendar) { selected = nil }
    }

    private var totalsTitle: LocalizedStringKey {
        switch range {
        case .today: "phone.usage.range.today"
        case .sevenDays: "phone.usage.inspect.week_totals"
        case .thirtyDays: "phone.usage.inspect.month_totals"
        case .all: "phone.usage.inspect.all_totals"
        }
    }

    private var inspectButton: some View {
        let isOpen = selectedIndex != nil
        return Button {
            selected = isOpen ? nil : buckets.last?.date
        } label: {
            HStack(spacing: 5) {
                if range == .all {
                    Text(weekly ? "phone.usage.chart.weekly_trend" : "phone.usage.chart.daily_activity")
                        .font(.headline)
                } else {
                    Text("phone.usage.inspect.daily")
                        .font(.subheadline.weight(.semibold))
                }
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.caption.bold())
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(weekly ? "phone.usage.inspect.weekly" : "phone.usage.inspect.daily"))
        .multilineTextAlignment(.leading)
        .accessibilityValue(inspectedValue)
        .accessibilityAdjustableAction(adjustSelection)
    }

    private var inspectedValue: Text {
        guard let selectedIndex else { return Text("phone.accessibility.collapsed") }
        let bucket = buckets[selectedIndex]
        return Text(verbatim: "\(dateText(bucket.date)), \(totalText(bucket))")
    }

    private var chartPicker: some View {
        Picker("phone.usage.chart.mode", selection: $showsCalendar) {
            Text("phone.usage.chart.calendar").tag(true)
            Text("phone.usage.chart.bar").tag(false)
        }
        .pickerStyle(.segmented)
    }

    private func totalText(_ bucket: CompanionActivity.Bucket) -> String {
        guard bucket.hasReading else {
            return AppLocalization.string("phone.usage.inspect.no_data", bundle: .main, locale: locale)
        }
        return AppLocalization.format(
            bucket.total == 1 ? "phone.usage.inspect.tokens.one" : "phone.usage.inspect.tokens",
            bundle: .main, locale: locale, MetricFormatters.formatTokens(bucket.total)
        )
    }

    private func controls(_ index: Int, bucket: CompanionActivity.Bucket) -> some View {
        let date = dateText(bucket.date)
        let value = totalText(bucket)
        let reading = VStack(spacing: 4) {
            Text(date).font(.subheadline.weight(.medium))
            Text(value).font(QuotaStyle.number(.headline))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date)
        .accessibilityValue(value)
        .accessibilityAdjustableAction(adjustSelection)
        let previous = Button {
            step(from: index, by: -1)
        } label: {
            Image(systemName: "chevron.backward").frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(Text(weekly ? "phone.usage.inspect.previous_week" : "phone.usage.inspect.previous_day"))
        .disabled(index == buckets.startIndex)
        let next = Button {
            step(from: index, by: 1)
        } label: {
            Image(systemName: "chevron.forward").frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(Text(weekly ? "phone.usage.inspect.next_week" : "phone.usage.inspect.next_day"))
        .disabled(index == buckets.count - 1)
        return Group {
            if size.isAccessibilitySize {
                VStack {
                    reading
                    HStack {
                        previous
                        Spacer()
                        next
                    }
                }
            } else {
                HStack(spacing: 0) {
                    previous
                    reading
                    next
                }
            }
        }
    }

    private func adjustSelection(_ direction: AccessibilityAdjustmentDirection) {
        switch direction {
        case .increment: step(from: selectedIndex ?? -1, by: 1)
        case .decrement: step(from: selectedIndex ?? buckets.endIndex, by: -1)
        @unknown default: break
        }
    }

    private func step(from index: Int, by delta: Int) {
        let newIndex = index + delta
        guard buckets.indices.contains(newIndex) else { return }
        selected = buckets[newIndex].date
    }

    private func dateText(_ date: Date) -> String {
        let calendar = CompanionActivity.calendar
        var style = Date.FormatStyle.dateTime.year().month().day().locale(locale)
        style.timeZone = .gmt
        guard weekly, let first = activity.days.first?.date, let last = activity.days.last?.date,
              let end = calendar.date(byAdding: .day, value: 6, to: date) else {
            return date.formatted(style)
        }
        let start = max(first, date)
        let finish = min(last, end)
        if start == finish { return start.formatted(style) }
        let interval = Date.IntervalFormatStyle(locale: locale, timeZone: .gmt).year().month().day()
        return (start..<finish).formatted(interval)
    }

    private func families(in bucket: CompanionActivity.Bucket) -> some View {
        let entries = CompanionModelFamily.allCases.filter { bucket.families[$0, default: 0] > 0 }
            .sorted { bucket.families[$0, default: 0] > bucket.families[$1, default: 0] }
        return VStack(spacing: 8) {
            Divider()
            ForEach(entries, id: \.self) { family in
                let count = bucket.families[family, default: 0]
                let layout = size.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    HStack {
                        Circle().fill(family.color).frame(width: 8, height: 8)
                        Text(family.displayName(locale: locale)).font(.subheadline)
                    }
                    if !size.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(MetricFormatters.formatTokens(count))
                        .font(QuotaStyle.number(.subheadline))
                        .accessibilityLabel(Text(LocalizedStringResource("phone.usage.model.tokens", defaultValue: "\(count) tokens")))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct ActivityCalendar: View {
    let activity: CompanionActivity
    @Binding var selected: Date?
    @Environment(\.locale) private var locale

    var body: some View {
        let columns = activity.weeks
        let days = Dictionary(uniqueKeysWithValues: activity.days.map { ($0.date, $0.total) })
        let peak = max(1, days.values.max() ?? 0)
        let calendar = CompanionActivity.calendar
        let cell: CGFloat = 10
        let gap: CGFloat = 2
        let pitch = cell + gap
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: gap) {
                    ForEach(columns) { week in
                        let components = calendar.dateComponents([.day, .month], from: week.date)
                        VStack(spacing: gap) {
                            Color.clear.frame(width: cell, height: 18)
                                .overlay(alignment: .leading) {
                                    if let day = components.day, day <= 7 {
                                        Text(week.date, format: .dateTime.month(.abbreviated).locale(locale))
                                            .font(.caption2)
                                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .frame(width: 42, alignment: .leading)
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
                                                RoundedRectangle(cornerRadius: 2).strokeBorder(Color.primary, lineWidth: 1.5)
                                            }
                                        }
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .id(week.date)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(week.date, format: .dateTime.month().day().locale(locale)))
                        .accessibilityValue(
                            week.hasReading ? AppLocalization.format(
                                week.total == 1 ? "phone.usage.calendar.week_accessibility.one" : "phone.usage.calendar.week_accessibility",
                                bundle: .main,
                                locale: locale,
                                MetricFormatters.formatTokens(week.total)
                            ) : AppLocalization.string("phone.usage.inspect.no_data", bundle: .main, locale: locale)
                        )
                    }
                }
                .padding(.trailing, 24)
                .contentShape(Rectangle())
                .onTapGesture { location in
                    guard location.x >= 0, location.x < CGFloat(columns.count) * pitch,
                          location.y >= 20, location.y < 20 + 7 * pitch else { return }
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
            .onChange(of: selected) { _, date in
                if let date, let week = calendar.dateInterval(of: .weekOfYear, for: date) {
                    reader.scrollTo(week.start)
                }
            }
        }
        .environment(\.timeZone, .gmt)
        .environment(\.calendar, calendar)
    }
}

private struct DailyUsageChart: View {
    let buckets: [CompanionActivity.Bucket]
    let weekly: Bool
    @Binding var selected: Date?
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size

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
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    if let selected,
                       let end = CompanionActivity.calendar.date(byAdding: unit, value: 1, to: selected),
                       let left = proxy.position(forX: selected), let right = proxy.position(forX: end) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(.primary.opacity(0.06))
                            .strokeBorder(.primary, lineWidth: 1.5)
                            .frame(width: max(4, right - left), height: plot.height)
                            .position(x: plot.minX + (left + right) / 2, y: plot.midY)
                            .allowsHitTesting(false)
                    }
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard plot.contains(location),
                                  let date = proxy.value(atX: location.x - plot.minX, as: Date.self),
                                  let bucket = CompanionActivity.calendar.dateInterval(of: unit, for: date)?.start,
                                  buckets.contains(where: { $0.date == bucket }) else { return }
                            selected = selected == bucket ? nil : bucket
                        }
                }
            }
        }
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
            AxisMarks(values: .automatic(desiredCount: size.isAccessibilitySize ? 3 : 5)) { _ in
                AxisValueLabel(format: .dateTime.month(.defaultDigits).day().locale(locale), centered: true)
            }
        }
        .environment(\.timeZone, .gmt)
        .environment(\.calendar, CompanionActivity.calendar)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(height: 178)
    }
}

private struct FamilyUsageDetail: View {
    let family: CompanionModelFamily
    let summary: CompanionUsageSummary
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let entry = FamilyUsageDistribution(summary.familyUsage).ranked.first { $0.id == family }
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
                            Text(MetricFormatters.formatOptionalTokens(entry?.usage.tokens))
                                .font(QuotaStyle.number(.title2))
                            if !size.isAccessibilitySize { Spacer(minLength: 4) }
                            Text(verbatim: entry?.percentage ?? "—")
                                .font(QuotaStyle.number(.headline))
                                .foregroundStyle(.secondary)
                        }
                        QuotaBar(fraction: entry?.share ?? 0, tint: family.color, height: 7)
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
                                requests: model.completeRequests,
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
                        requests: model.completeRequests,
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
                    requests: rank.completeRemainingRequests,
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
    let requests: Int?
    let tokens: Int64
    let estimatedCostUsd: Double?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let stacked = size >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: QuotaStyle.medium))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                title.font(.body.weight(.medium))
                if let requests {
                    Text(LocalizedStringResource("phone.usage.model.requests", defaultValue: "\(requests) requests"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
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
