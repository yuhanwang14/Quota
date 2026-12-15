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
                .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Group {
                        if context.attributes.example {
                            Label("widget.activity.sample", systemImage: "gauge.with.dots.needle.67percent")
                        } else {
                            ViewThatFits(in: .horizontal) {
                                Label("widget.quota.remaining_title", systemImage: "gauge.with.dots.needle.67percent")
                                Label("widget.quota.title", systemImage: "gauge.with.dots.needle.67percent")
                            }
                        }
                    }
                    .font(.subheadline.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.leading, 4)
                    .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StopActivityButton()
                        .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        LiveDials(state: context.state)
                        LiveNumbers(context: context)
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                    .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
                }
            } compactLeading: {
                CompactIslandLeading(context: context)
                    .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
            } compactTrailing: {
                Group {
                    if context.isStale {
                        Image(systemName: "clock").accessibilityLabel(Text("widget.activity.awaiting_update"))
                    } else {
                        Text(MetricFormatters.formatOptionalTokens(context.state.tokens))
                            .font(QuotaStyle.number(.caption))
                            .lineLimit(1).minimumScaleFactor(0.65).privacySensitive()
                    }
                }
                .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
            } minimal: {
                Image(systemName: context.isStale ? "clock" : "gauge.with.dots.needle.67percent")
                    .foregroundStyle(.mint)
                    .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
            }
            .widgetURL(GlanceDestination.quota.url)
            .keylineTint(.mint)
        }
    }
}

private struct CompactIslandLeading: View {
    let context: ActivityViewContext<QuotaActivity>
    @Environment(\.locale) private var locale

    var body: some View {
        if context.attributes.example {
            Image(systemName: "sparkles").foregroundStyle(.mint)
        } else {
            HStack(spacing: 2) {
                ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                    QuotaRing(fraction: context.state.remaining(family), tint: family.color, lineWidth: 2.5)
                        .frame(width: 12, height: 12)
                        .accessibilityLabel(
                            AppLocalization.format(
                                "widget.quota.ring.accessibility",
                                bundle: .main,
                                locale: locale,
                                family.displayName(locale: locale),
                                MetricFormatters.formatPercent(context.state.remaining(family))
                            )
                        )
                }
            }
            .privacySensitive()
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
    @Environment(\.locale) private var locale

    var body: some View {
        Link(destination: GlanceDestination.usage.url) {
            HStack(spacing: 6) {
                if context.attributes.example { Text("widget.activity.sample").foregroundStyle(.mint) }
                if context.isStale {
                    Label("widget.activity.awaiting_update", systemImage: "clock")
                    Spacer(minLength: 0)
                    Text(context.state.updatedAt ?? context.state.generatedAt, style: .time)
                } else {
                    Text("widget.usage.period.today_short").foregroundStyle(.secondary)
                    Text(MetricFormatters.formatOptionalTokens(context.state.tokens))
                        .font(QuotaStyle.number(.headline))
                    Text(context.state.tokens == 1 ? "widget.usage.tokens_unit.one" : "widget.usage.tokens_unit").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if let requests = context.state.requests {
                        ViewThatFits(in: .horizontal) {
                            Text(
                                AppLocalization.string(
                                    LocalizedStringResource("widget.activity.requests", defaultValue: "\(requests) requests"),
                                    locale: locale
                                )
                            )
                            Text(
                                AppLocalization.format(
                                    "widget.activity.requests_compact",
                                    bundle: .main,
                                    locale: locale,
                                    requests.formatted(.number.locale(locale))
                                )
                            )
                        }
                    } else {
                        Text("widget.activity.requests_missing")
                    }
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
        .accessibilityLabel(Text("widget.activity.stop"))
    }
}
#endif
