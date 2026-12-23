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
                .widgetURL(context.state.lowestFamily == nil ? GlanceDestination.usage.url : GlanceDestination.quota.url)
                .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Group {
                        if context.attributes.example {
                            Label("widget.activity.sample", systemImage: "gauge.with.dots.needle.67percent")
                        } else if context.state.lowestFamily == nil {
                            Label("control.usage.button", systemImage: "chart.bar.fill")
                        } else {
                            ViewThatFits(in: .horizontal) {
                                Label("widget.quota.remaining_title", systemImage: "gauge.with.dots.needle.67percent")
                                Label("widget.quota.remaining_short", systemImage: "gauge.with.dots.needle.67percent")
                            }
                        }
                    }
                    .font(.subheadline.bold())
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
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
                        LiveDials(state: context.state, isStale: context.isStale)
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
                CompactIslandTrailing(context: context)
                    .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
            } minimal: {
                MinimalIsland(context: context)
                    .modifier(WidgetLocaleModifier(languageCode: WidgetOptions.appLanguage))
            }
            .widgetURL(context.state.lowestFamily == nil ? GlanceDestination.usage.url : GlanceDestination.quota.url)
            .keylineTint(.mint)
        }
    }
}

private extension QuotaActivity.ContentState {
    var lowestFamily: CompanionModelFamily? {
        CompanionModelFamily.ringFamilies
            .filter { remaining($0) != nil }
            .min { (remaining($0) ?? 1) < (remaining($1) ?? 1) }
    }
}

private struct MinimalIsland: View {
    let context: ActivityViewContext<QuotaActivity>

    var body: some View {
        Group {
            if context.isStale {
                Image(systemName: "clock").accessibilityLabel(Text("widget.activity.awaiting_update"))
            } else if context.state.lowestFamily == nil {
                Image(systemName: "chart.bar.fill").accessibilityLabel(Text("control.usage.button"))
            } else {
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .accessibilityLabel(Text("widget.quota.remaining_title"))
            }
        }
        .font(.headline)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .foregroundStyle(.mint)
    }
}

private struct CompactIslandLeading: View {
    let context: ActivityViewContext<QuotaActivity>
    @Environment(\.locale) private var locale

    var body: some View {
        if context.isStale {
            MinimalIsland(context: context)
        } else if context.attributes.example {
            Image(systemName: "sparkles").foregroundStyle(.mint).accessibilityLabel(Text("widget.activity.sample"))
        } else if let lowest = context.state.lowestFamily {
            let labels = WidgetAccessibility(locale: locale)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) {
                    ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                        let fraction = context.state.remaining(family)
                        Group {
                            if fraction == 0 {
                                Image(systemName: "0.circle.fill").resizable().scaledToFit()
                            } else if let fraction {
                                QuotaRing(fraction: fraction, tint: family.color, lineWidth: 2.5)
                            } else {
                                Image(systemName: "minus").font(.caption2.weight(.bold))
                            }
                        }
                        .frame(width: 12, height: 12)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(labels.quota(family, fraction: fraction))
                    }
                }
                .fixedSize()
                let fraction = context.state.remaining(lowest)
                QuotaRing(fraction: fraction, tint: lowest.color, lineWidth: 2)
                    .frame(width: 25, height: 25)
                    .overlay {
                        Text(MetricFormatters.formatPercent(fraction))
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .frame(width: 19)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(labels.quota(lowest, fraction: fraction, lowest: true))
                MinimalIsland(context: context)
            }
            .privacySensitive()
        } else {
            MinimalIsland(context: context)
        }
    }
}

private struct CompactIslandTrailing: View {
    let context: ActivityViewContext<QuotaActivity>
    @Environment(\.locale) private var locale

    var body: some View {
        if !context.isStale, let count = context.state.tokens {
            ViewThatFits(in: .horizontal) {
                Text(MetricFormatters.formatTokens(count))
                    .font(QuotaStyle.number(.caption))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 2)
                    .frame(minWidth: 36)
                    .accessibilityLabel(WidgetAccessibility(locale: locale).usage(count, weekly: false, isStale: false))
                Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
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
            LiveDials(state: context.state, isStale: context.isStale)
        }
    }
}

private struct LiveDials: View {
    let state: QuotaActivity.ContentState

    let isStale: Bool

    var body: some View {
        if state.lowestFamily != nil {
            HStack(spacing: 14) {
                ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                    WidgetInstrument(
                        family: family, fraction: state.remaining(family),
                        dual: state.dualLayerRemaining(family), isStale: isStale
                    )
                }
            }
            .frame(height: 78)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .opacity(isStale ? 0.8 : 1)
            .privacySensitive()
        }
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
                    let updated = context.state.updatedAt ?? context.state.generatedAt
                    ViewThatFits(in: .horizontal) {
                        Label("widget.activity.awaiting_update", systemImage: "clock")
                        Text("widget.activity.awaiting_update")
                    }
                    Spacer(minLength: 0)
                    ViewThatFits(in: .horizontal) {
                        Text(updated, format: .dateTime.month().day().hour().minute())
                        Text(updated, format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute())
                            .font(.caption)
                    }
                    .accessibilityLabel(Text(updated, format: .dateTime.month().day().hour().minute()))
                } else {
                    HStack(spacing: 5) {
                        Text("widget.usage.period.today_short").foregroundStyle(.secondary)
                        Text(MetricFormatters.formatOptionalTokens(context.state.tokens))
                            .font(QuotaStyle.number(.headline))
                            .layoutPriority(1)
                        if let count = context.state.tokens {
                            Text(count == 1 ? "widget.usage.tokens_unit.one" : "widget.usage.tokens_unit")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .layoutPriority(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(WidgetAccessibility(locale: locale).usage(context.state.tokens, weekly: false, isStale: false))
                    Spacer(minLength: 0)
                    if let requests = context.state.completeRequests {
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
                            Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                        }
                    }
                }
            }
            .font(.subheadline.monospacedDigit())
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .lineLimit(1).minimumScaleFactor(0.7)
            .privacySensitive()
        }
    }
}

private struct StopActivityButton: View {
    var body: some View {
        Button(intent: StopQuotaActivity()) {
            Image(systemName: "stop.fill").font(.caption).frame(width: 30, height: 30)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel(Text("widget.activity.stop"))
    }
}
#endif
