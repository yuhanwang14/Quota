import QuotaDesign
import QuotaShared
import SwiftUI

struct WatchDashboard: View {
    let receiver: WatchReceiver

    var body: some View {
        if let summary = receiver.summary {
            TimelineView(.everyMinute) { context in
                WatchReadings(receiver: receiver, summary: summary, now: context.date)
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
    case quota, usage, models, localModel

    var title: LocalizedStringKey {
        switch self {
        case .quota: "watch.quota.title"
        case .usage: "watch.usage.title"
        case .models: "watch.models.title"
        case .localModel: "watch.local_model.title"
        }
    }
}

private enum WatchDetail: Hashable {
    case windows(CompanionModelFamily)
    case tokens, models

    func isAvailable(in summary: WatchSummary) -> Bool {
        switch self {
        case .windows(let family):
            summary.rings.first { $0.family == family }?.dualLayerRemaining != nil
        case .tokens:
            summary.inputTokens != nil || summary.outputTokens != nil
        case .models:
            summary.topModels?.isEmpty == false
        }
    }
}

private struct WatchReadings: View {
    let receiver: WatchReceiver
    let summary: WatchSummary
    let now: Date
    #if DEBUG && targetEnvironment(simulator)
    @State private var page: WatchPage = ProcessInfo.processInfo.arguments.contains("--preview-splash") ? .localModel : .quota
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
                if let model = summary.localModel {
                    localModelPage(model).tag(WatchPage.localModel)
                }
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
                }
            }
        }
        .onChange(of: summary) { previous, incoming in
            if page == .localModel && incoming.localModel == nil {
                page = .quota
            }
            if previous.isExample != incoming.isExample || path.last?.isAvailable(in: incoming) == false {
                path.removeAll()
            }
        }
        .monospacedDigit()
    }

    private var quotaDate: Date { summary.quotaUpdatedAt ?? summary.generatedAt }
    private var usageDate: Date { summary.usageUpdatedAt ?? summary.generatedAt }
    private var tokenTitle: LocalizedStringKey {
        summary.isToday(at: now) ? "watch.tokens.today" : "watch.tokens.last_day"
    }

    private var quota: some View {
        let hasWindows = summary.rings.contains { $0.dualLayerRemaining != nil }
        return ScrollView {
            VStack(spacing: 4) {
                ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                    let ring = summary.rings.first { $0.family == family }
                    let reading = WatchGauge(
                        title: family.displayName(locale: locale),
                        family: family,
                        fraction: ring?.remainingFraction,
                        alert: ring?.alertLevel ?? .none,
                        stale: now.timeIntervalSince(quotaDate) >= CompanionSnapshot.staleAge
                    )
                    if ring?.dualLayerRemaining != nil {
                        NavigationLink(value: WatchDetail.windows(family)) {
                            HStack(spacing: 3) {
                                reading
                                Image(systemName: "chevron.forward")
                                    .font(.caption2.weight(.semibold))
                                    .frame(width: 10)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        reading.padding(.trailing, hasWindows ? 13 : 0)
                    }
                }
                freshness(quotaDate)
            }
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private func windows(for family: CompanionModelFamily) -> some View {
        let pair = summary.rings.first { $0.family == family }?.dualLayerRemaining
        let stale = now.timeIntervalSince(quotaDate) >= CompanionSnapshot.staleAge
        return ScrollView {
            VStack(spacing: QuotaStyle.small) {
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
        ScrollView {
            VStack(spacing: 4) {
                if summary.inputTokens != nil || summary.outputTokens != nil {
                    NavigationLink(value: WatchDetail.tokens) {
                        tokenHeadline(summary.todayTokens)
                            .overlay(alignment: .trailing) {
                                Image(systemName: "chevron.forward")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("watch.tokens.details"))
                } else {
                    tokenHeadline(summary.todayTokens)
                }
                metric("watch.metrics.requests", summary.requests.map { MetricFormatters.formatTokensExact(Int64($0)) })
                metric("watch.metrics.cache_hit", summary.cacheHitRate.map { MetricFormatters.formatPercent($0) })
                metric("watch.metrics.api_estimate", summary.estimatedCostUsd.map { "~\(MetricFormatters.formatCostUsd($0))" })
                freshness(usageDate)
            }
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private func tokenHeadline(_ count: Int64?) -> some View {
        VStack(spacing: 0) {
            Text(tokenTitle).font(.footnote).foregroundStyle(.secondary)
            WatchTokens(count: count)
                .font(QuotaStyle.number(.title))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : QuotaStyle.transition, value: count)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var tokenDetails: some View {
        ScrollView {
            VStack(spacing: QuotaStyle.small) {
                tokenHeadline(summary.todayTokens)
                metric("watch.metrics.input", summary.inputTokens.map(MetricFormatters.formatTokens))
                metric("watch.metrics.output", summary.outputTokens.map(MetricFormatters.formatTokens))
                freshness(usageDate)
            }
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .navigationTitle("watch.tokens.details")
    }

    private func localModelPage(_ model: LocalModelSummary) -> some View {
        let today = model.today
        let stale = now.timeIntervalSince(summary.generatedAt) >= CompanionSnapshot.staleAge
        return ScrollView {
            VStack(spacing: 4) {
                WatchLocalModelControl(model: model, receiver: receiver, stale: stale)
                if stale { freshness(summary.generatedAt) }
                HStack(spacing: 4) {
                    Text(tokenTitle).font(.caption2).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    WatchTokens(count: today?.totalTokens)
                        .font(QuotaStyle.number(.title3))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .accessibilityElement(children: .combine)
                metric("watch.metrics.requests", today.map { MetricFormatters.formatTokensExact(Int64($0.requests)) })
                metric("watch.local_model.api_fee", AppLocalization.string("watch.local_model.fee_value", bundle: .main, locale: locale))
                if let speed = today?.throughputTokensPerSec {
                    let value = speed.formatted(.number.precision(.fractionLength(1)).locale(locale))
                    metric("watch.local_model.speed", value)
                        .accessibilityLabel(AppLocalization.format(
                            "watch.local_model.speed_accessibility", bundle: .main, locale: locale, value
                        ))
                }
                if !stale { freshness(summary.generatedAt) }
            }
            .padding(.horizontal, 10)
        }
        .defaultScrollAnchor(.center, for: .alignment)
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
        ScrollView {
            VStack(spacing: 4) {
                if let rows = summary.topModels, !rows.isEmpty {
                    NavigationLink(value: WatchDetail.models) {
                        VStack(spacing: 5) {
                            HStack(spacing: 4) {
                                Text(tokenTitle).font(.footnote.weight(.medium))
                                Image(systemName: "chevron.forward")
                                    .font(.caption2.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(.secondary)
                            ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { _, model in
                                WatchModelRow(model: model, detailed: false)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("watch.models.details"))
                    freshness(usageDate)
                } else {
                    modelsHeader
                    modelsEmpty
                }
            }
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
                    modelsEmpty
                }
            } header: {
                modelsHeader
            }
        }
        .navigationTitle("watch.models.title")
    }

    private var modelsHeader: some View {
        VStack(spacing: 2) {
            Text(tokenTitle).font(.footnote).accessibilityAddTraits(.isHeader)
            freshness(usageDate)
        }
    }

    private var modelsEmpty: some View {
        Text("watch.models.empty")
            .font(.footnote)
            .foregroundStyle(.secondary)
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

private struct WatchLocalModelControl: View {
    let model: LocalModelSummary
    let receiver: WatchReceiver
    let stale: Bool

    var body: some View {
        let changing = receiver.isChangingLocalModel
        HStack(spacing: 3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: LocalModelSummary.displayName)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 4) {
                    if changing || model.state == .starting {
                        ProgressView().controlSize(.mini).frame(width: 14, height: 14).accessibilityHidden(true)
                    } else {
                        Image(systemName: "cpu").foregroundStyle(.indigo).accessibilityHidden(true)
                    }
                    Text(status).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption2)
            }
            .layoutPriority(1)
            if model.remoteControlEnabled {
                Spacer(minLength: 0)
                Toggle(isOn: Binding(
                    get: { model.state.isEnabled },
                    set: { receiver.setLocalModelEnabled($0, revision: model.revision) }
                )) {
                    Text(verbatim: LocalModelSummary.displayName)
                }
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(.indigo)
                .disabled(stale || changing || model.state == .starting || model.state == .unavailable)
                .id(receiver.requestID)
            }
        }
        if !stale, model.remoteControlEnabled, let target = receiver.retryTarget, let error {
            Text(error).font(.footnote).foregroundStyle(.orange)
            Button("watch.local_model.retry", systemImage: "arrow.clockwise") {
                receiver.setLocalModelEnabled(target, revision: model.revision)
            }
        }
    }

    private var status: LocalizedStringKey {
        if receiver.isChangingLocalModel {
            return receiver.localModelResult == .accepted ? "watch.local_model.waiting" : "watch.local_model.connecting"
        }
        switch model.state {
        case .off: return "watch.local_model.off"
        case .starting: return "watch.local_model.starting"
        case .ready: return "watch.local_model.ready"
        case .idle: return "watch.local_model.idle"
        case .unavailable: return "watch.local_model.unavailable"
        }
    }

    private var error: LocalizedStringKey? {
        switch receiver.localModelResult {
        case .busy: "watch.local_model.busy"
        case .expired: "watch.local_model.expired"
        case .offline: "watch.local_model.offline"
        case .unavailable: "watch.local_model.failed"
        case .accepted, nil: nil
        }
    }
}

private struct WatchGauge: View {
    let title: String
    let family: CompanionModelFamily
    let fraction: Double?
    let alert: CompanionAlertLevel
    let stale: Bool
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let percent = MetricFormatters.formatPercent(fraction)
        WatchPair {
            HStack(spacing: 5) {
                QuotaDial(fraction: fraction, tint: family.color)
                    .frame(width: 23, height: 23)
                    .opacity(stale ? 0.45 : 1)
                    .animation(reduceMotion ? nil : QuotaStyle.transition, value: fraction)
                    .accessibilityHidden(true)
                Text(title).font(.body.weight(.medium))
            }
        } value: {
            HStack(spacing: 3) {
                if let symbol = alert.symbolName {
                    Image(systemName: symbol)
                        .font(.caption2)
                        .foregroundStyle(alert.color ?? .primary)
                        .accessibilityLabel(Text("watch.accessibility.low_quota"))
                }
                Text(percent)
                    .font(QuotaStyle.number(.headline))
                    .accessibilityLabel(fraction == nil
                        ? Text("watch.accessibility.unavailable")
                        : Text(AppLocalization.format("watch.accessibility.remaining", bundle: .main, locale: locale, percent)))
            }
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}

private struct WatchModelRow: View {
    let model: WatchModelUsage
    let detailed: Bool
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Circle()
                .fill(model.family.color)
                .frame(width: 6, height: 6)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if detailed {
                    name
                    WatchPair {
                        tokens
                    } value: {
                        Text(LocalizedStringResource("watch.models.requests", defaultValue: "\(model.requests) requests", locale: locale))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
                label.fixedSize()
                Spacer(minLength: 0)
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
