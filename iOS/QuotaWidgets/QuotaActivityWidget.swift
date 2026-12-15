#if os(iOS)
import ActivityKit
import QuotaDesign
import QuotaShared
import SwiftUI
import WidgetKit

struct QuotaActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: QuotaActivity.self) { context in
            ActivityPanel(context: context)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .activityBackgroundTint(.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
                .foregroundStyle(.white)
                .widgetURL(GlanceDestination.quota.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.example ? "示例" : "剩余额度", systemImage: "gauge.with.dots.needle.67percent")
                        .font(.subheadline.bold())
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StopActivityButton()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        LiveDials(state: context.state)
                        LiveNumbers(context: context)
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                if context.attributes.example {
                    Image(systemName: "sparkles").foregroundStyle(.mint)
                } else {
                    HStack(spacing: 2) {
                        ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                            QuotaRing(fraction: context.state.remaining(family), tint: family.color, lineWidth: 2.5)
                                .frame(width: 12, height: 12)
                                .accessibilityLabel("\(family.displayName) 剩余 \(MetricFormatters.formatPercent(context.state.remaining(family)))")
                        }
                    }
                    .privacySensitive()
                }
            } compactTrailing: {
                if context.isStale {
                    Image(systemName: "clock").accessibilityLabel("等待更新")
                } else {
                    Text(MetricFormatters.formatOptionalTokens(context.state.tokens))
                        .font(QuotaStyle.number(.caption))
                        .lineLimit(1).minimumScaleFactor(0.65).privacySensitive()
                }
            } minimal: {
                Image(systemName: context.isStale ? "clock" : "gauge.with.dots.needle.67percent")
                    .foregroundStyle(.mint)
            }
            .widgetURL(GlanceDestination.quota.url)
            .keylineTint(.mint)
        }
    }
}

private struct ActivityPanel: View {
    let context: ActivityViewContext<QuotaActivity>

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                LiveNumbers(context: context)
                StopActivityButton()
            }
            LiveDials(state: context.state)
        }
    }
}

private struct LiveDials: View {
    let state: QuotaActivity.ContentState

    var body: some View {
        HStack(spacing: 14) {
            ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                let dual = state.dualLayerRemaining(family)
                QuotaInstrument(
                    family: family,
                    fraction: state.remaining(family),
                    fiveHourFraction: dual?.fiveHour,
                    weeklyFraction: dual?.weekly,
                    compact: true
                )
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 78)
        .privacySensitive()
    }
}

private struct LiveNumbers: View {
    let context: ActivityViewContext<QuotaActivity>

    var body: some View {
        Link(destination: GlanceDestination.usage.url) {
            HStack(spacing: 6) {
                if context.attributes.example { Text("示例").foregroundStyle(.mint) }
                if context.isStale {
                    Label("等待更新", systemImage: "clock")
                    Spacer(minLength: 0)
                    Text(context.state.updatedAt ?? context.state.generatedAt, style: .time)
                } else {
                    Text("今日").foregroundStyle(.secondary)
                    Text(MetricFormatters.formatOptionalTokens(context.state.tokens))
                        .font(QuotaStyle.number(.headline))
                    Text("Token").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text("\(context.state.requests?.formatted() ?? "—") 次")
                }
            }
            .font(.subheadline.monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.7)
            .privacySensitive()
        }
    }
}

private struct StopActivityButton: View {
    var body: some View {
        Button(intent: StopQuotaActivity()) {
            Image(systemName: "stop.fill").font(.caption).frame(width: 26, height: 26)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .accessibilityLabel("结束实时活动")
    }
}
#endif
