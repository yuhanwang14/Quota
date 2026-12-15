import QuotaDesign
import QuotaShared
import SwiftUI

struct WatchDashboard: View {
    let summary: WatchSummary?

    var body: some View {
        NavigationStack {
            if let summary {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    ScrollView {
                        WatchReadings(summary: summary, now: context.date)
                    }
                }
                .navigationTitle(Text(summary.isExample ? LocalizedStringKey("watch.sample.title") : LocalizedStringKey("watch.quota.title")))
            } else {
                VStack(spacing: QuotaStyle.small) {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.title2)
                        .foregroundStyle(.blue)
                    Text("watch.empty.title").font(.headline)
                    Text("watch.empty.subtitle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .navigationTitle("Quota")
            }
        }
    }
}

private struct WatchReadings: View {
    let summary: WatchSummary
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        let updated = summary.quotaUpdatedAt ?? summary.generatedAt
        let stale = now.timeIntervalSince(updated) >= CompanionSnapshot.staleAge
        VStack(spacing: 5) {
            ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                let ring = summary.rings.first { $0.family == family }
                let familyName = family.displayName(locale: locale)
                let percent = MetricFormatters.formatPercent(ring?.remainingFraction)
                HStack(spacing: 7) {
                    QuotaDial(fraction: ring?.remainingFraction, tint: family.color)
                        .frame(width: 22, height: 22)
                        .opacity(stale ? 0.45 : 1)
                    Text(familyName).font(.body.weight(.medium))
                    Spacer(minLength: 0)
                    if let symbol = ring?.alertLevel.symbolName {
                        Image(systemName: symbol).font(.caption2)
                            .foregroundStyle(ring?.alertLevel.color ?? .primary)
                    }
                    Text(percent)
                        .font(QuotaStyle.number(.headline))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(minHeight: 25)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(familyName)
                .accessibilityValue(AppLocalization.format("watch.accessibility.remaining", bundle: .main, locale: locale, percent))
            }
            Divider()
            if let tokens = summary.todayTokens {
                HStack {
                    Text(summary.isToday(at: now) ? LocalizedStringKey("watch.tokens.today") : LocalizedStringKey("watch.tokens.last_day"))
                        .font(.footnote)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 2)
                    Text(MetricFormatters.formatTokens(tokens))
                        .font(QuotaStyle.number(.headline))
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 4) {
                Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
                Text(MetricFormatters.formatRelativeAge(since: updated, now: now, locale: locale))
            }
            .font(.caption2)
            .foregroundStyle(stale ? Color.orange : Color.secondary)
            .accessibilityElement(children: .combine)
            .padding(.bottom, 18)
            if let requests = summary.requests {
                LabeledContent("watch.metrics.requests", value: MetricFormatters.formatTokensExact(Int64(requests)))
                LabeledContent("watch.metrics.cache_hit", value: MetricFormatters.formatPercent(summary.cacheHitRate))
                if let date = summary.usageUpdatedAt {
                    let usageStale = now.timeIntervalSince(date) >= CompanionSnapshot.staleAge
                    HStack(spacing: 4) {
                        if usageStale {
                            Image(systemName: "clock.badge.exclamationmark")
                            Text(MetricFormatters.formatRelativeAge(since: date, now: now, locale: locale))
                        } else {
                            Text(date, format: .dateTime.month().day().hour().minute().locale(locale))
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(usageStale ? Color.orange : .secondary)
                }
            }
        }
        .padding(.horizontal, 5)
        .monospacedDigit()
    }
}
