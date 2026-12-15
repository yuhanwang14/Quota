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
                .navigationTitle(summary.isExample ? "示例" : "额度")
            } else {
                VStack(spacing: QuotaStyle.small) {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.title2)
                        .foregroundStyle(.blue)
                    Text("等待 iPhone 同步").font(.headline)
                    Text("在 iPhone 打开 Quota")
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

    var body: some View {
        let updated = summary.quotaUpdatedAt ?? summary.generatedAt
        let stale = now.timeIntervalSince(updated) >= CompanionSnapshot.staleAge
        VStack(spacing: 5) {
            ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                let ring = summary.rings.first { $0.family == family }
                HStack(spacing: 7) {
                    QuotaDial(fraction: ring?.remainingFraction, tint: family.color)
                        .frame(width: 22, height: 22)
                        .opacity(stale ? 0.45 : 1)
                    Text(family.displayName).font(.body.weight(.medium))
                    Spacer(minLength: 0)
                    if let symbol = ring?.alertLevel.symbolName {
                        Image(systemName: symbol).font(.caption2)
                            .foregroundStyle(ring?.alertLevel.color ?? .primary)
                    }
                    Text(MetricFormatters.formatPercent(ring?.remainingFraction))
                        .font(QuotaStyle.number(.headline))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(minHeight: 25)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(family.displayName)
                .accessibilityValue("剩余 \(MetricFormatters.formatPercent(ring?.remainingFraction))")
            }
            Divider()
            if let tokens = summary.todayTokens {
                HStack {
                    Text(summary.isToday(at: now) ? "今日 Token" : "上次 Token")
                        .font(.footnote)
                    Spacer(minLength: 2)
                    Text(MetricFormatters.formatTokens(tokens))
                        .font(QuotaStyle.number(.headline))
                }
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 4) {
                Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
                Text(MetricFormatters.formatRelativeAge(since: updated, now: now))
            }
            .font(.caption2)
            .foregroundStyle(stale ? Color.orange : Color.secondary)
            .accessibilityElement(children: .combine)
            .padding(.bottom, 18)
            if let requests = summary.requests {
                LabeledContent("请求", value: MetricFormatters.formatTokensExact(Int64(requests)))
                LabeledContent("缓存命中", value: MetricFormatters.formatPercent(summary.cacheHitRate))
                if let date = summary.usageUpdatedAt {
                    let usageStale = now.timeIntervalSince(date) >= CompanionSnapshot.staleAge
                    HStack(spacing: 4) {
                        if usageStale {
                            Image(systemName: "clock.badge.exclamationmark")
                            Text(MetricFormatters.formatRelativeAge(since: date, now: now))
                        } else {
                            Text(date, format: .dateTime.month().day().hour().minute())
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
