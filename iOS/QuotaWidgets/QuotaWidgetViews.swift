import QuotaDesign
import QuotaShared
import SwiftUI
import WidgetKit

struct QuotaWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QuotaEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            let stale = snapshot.isQuotaStale(now: entry.date)
            switch family {
            case .systemLarge:
                DashboardWidget(snapshot: snapshot, now: entry.date)
            case .systemMedium:
                let windows = snapshot.lowestWindows(limit: 2)
                if windows.isEmpty {
                    FamilyDashboard(snapshot: snapshot, now: entry.date)
                } else {
                    MediumQuotaView(snapshot: snapshot, windows: windows, now: entry.date)
                }
            #if os(iOS)
            case .accessoryCircular:
                if let ring = snapshot.lowestRing {
                    CircularQuotaView(ring: ring, isStale: stale)
                } else {
                    MissingQuotaView(isStale: stale, circular: true)
                }
            case .accessoryRectangular:
                if snapshot.lowestRing != nil {
                    RectangularQuotaView(snapshot: snapshot, isStale: stale)
                } else {
                    MissingQuotaView(isStale: stale)
                }
            case .accessoryInline:
                if let lowest = snapshot.lowestRing {
                    InlineQuotaView(snapshot: snapshot, lowest: lowest, isStale: stale)
                } else {
                    MissingQuotaView(isStale: stale, inline: true)
                }
            #endif
            default:
                if snapshot.lowestRing != nil {
                    SmallQuotaView(snapshot: snapshot, now: entry.date)
                } else {
                    MissingQuotaView(isStale: stale)
                }
            }
        } else {
            NotSyncedView(family: family)
        }
    }
}

struct MissingQuotaView: View {
    let isStale: Bool
    var circular = false
    var inline = false
    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            if inline {
                Label("widget.quota.no_gauges", systemImage: isStale ? "clock.fill" : "gauge.with.dots.needle.0percent")
                    .lineLimit(1)
            } else {
                VStack(spacing: 4) {
                    if isStale {
                        Image(systemName: "clock.fill")
                    }
                    Text("widget.quota.no_gauges")
                        .font(circular ? .caption2.weight(.medium) : .subheadline.weight(.medium))
                        .lineLimit(circular ? 2 : 1)
                    if !circular {
                        Text("widget.quota.open")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, circular ? 10 : 0)
            }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...(circular ? DynamicTypeSize.large : .xxLarge))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetAccessibility(locale: locale).stale(
            AppLocalization.string("widget.quota.no_gauges", bundle: .main, locale: locale), when: isStale
        ))
        .accessibilityHint(Text("widget.quota.open"))
    }
}

struct SmallQuotaView: View {
    let snapshot: CompanionSnapshot
    let now: Date
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let isStale = snapshot.isQuotaStale(now: now)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    Text("widget.quota.remaining_title")
                    Text("widget.quota.remaining_short")
                }
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                WidgetFreshness(snapshot: snapshot, now: now)
                if let symbol = snapshot.overallAlertLevel.symbolName {
                    Image(systemName: symbol)
                        .font(.caption)
                        .foregroundStyle(snapshot.overallAlertLevel.color ?? .primary)
                        .accessibilityLabel(Text("widget.quota.low"))
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            Group {
                if size.isAccessibilitySize {
                    QuotaRows(snapshot: snapshot, isStale: isStale)
                        .font(.caption)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                } else {
                    HStack(spacing: 6) {
                        ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                            CompactFamilyRing(family: family, ring: snapshot.ring(for: family), isStale: isStale)
                        }
                    }
                    .opacity(isStale ? 0.8 : 1)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct CompactFamilyRing: View {
    let family: CompanionModelFamily
    let ring: CompanionRing?
    let isStale: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                QuotaRing(fraction: ring?.remainingFraction, tint: family.color, lineWidth: 5)
                Text(MetricFormatters.formatPercent(ring?.remainingFraction))
                    .font(QuotaStyle.number(.caption))
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .padding(.horizontal, 6)
            }
            .aspectRatio(1, contentMode: .fit)
            Text(family.displayName(locale: locale))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetAccessibility(locale: locale).quota(
            family, fraction: ring?.remainingFraction, isStale: isStale
        ))
        .accessibilityValue(Text("widget.quota.low"), isEnabled: ring?.alertLevel.symbolName != nil)
    }
}

struct WidgetInstrument: View {
    let family: CompanionModelFamily
    let fraction: Double?
    let dual: (fiveHour: Double, weekly: Double)?
    let isStale: Bool
    var alert: CompanionAlertLevel = .none
    @Environment(\.locale) private var locale

    var body: some View {
        QuotaInstrument(
            family: family, fraction: fraction, fiveHourFraction: dual?.fiveHour,
            weeklyFraction: dual?.weekly, alert: alert, compact: true
        )
        .frame(maxWidth: .infinity)
        .accessibilityLabel(WidgetAccessibility(locale: locale).stale(family.displayName(locale: locale), when: isStale))
        .accessibilityValue(Text("widget.accessibility.unavailable"), isEnabled: fraction == nil)
    }
}

struct WidgetFreshness: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        if snapshot.isQuotaStale(now: now) {
            StaleAgeLabel(since: snapshot.quotaFreshnessDate, now: now)
        }
    }
}

private struct MediumQuotaView: View {
    let snapshot: CompanionSnapshot
    let windows: [RankedWindow]
    let now: Date
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let hasGauges = snapshot.lowestRing != nil
        HStack(alignment: .top, spacing: 16) {
            if hasGauges {
                SmallQuotaView(snapshot: snapshot, now: now)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(hasGauges ? "widget.quota.lowest_windows" : "widget.quota.remaining_title")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    if !hasGauges {
                        Spacer(minLength: 4)
                        WidgetFreshness(snapshot: snapshot, now: now)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                ForEach(windows) { window in
                    LowWindowRow(rankedWindow: window, now: now, compact: size.isAccessibilitySize)
                        .frame(maxHeight: .infinity)
                }
                .opacity(snapshot.isQuotaStale(now: now) ? 0.8 : 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct LowWindowRow: View {
    let rankedWindow: RankedWindow
    let now: Date
    let compact: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        let window = rankedWindow.window
        let account = rankedWindow.account
        let alertColor = window.alertLevel.color
        let percent = MetricFormatters.formatPercent(rankedWindow.remainingFraction)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if let service = account.displayedService {
                    QuotaServiceMark(service, size: 13)
                }
                Text(account.localizedName(locale: locale))
                    .fontWeight(.semibold)
                Text(window.localizedLabel(locale: locale))
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                Text(percent)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(alertColor ?? .primary)
                    .layoutPriority(2)
                    .accessibilityLabel(Text("widget.quota.remaining_short"))
                    .accessibilityValue(percent)
            }
            .font(.caption)
            if !compact {
                QuotaBar(
                    fraction: rankedWindow.remainingFraction,
                    tint: alertColor ?? account.displayedService?.color ?? rankedWindow.group.family.color,
                    height: 4
                )
                .accessibilityHidden(true)
            }
            if let date = window.resetsAt {
                Text(window.isExpiry == true
                     ? CompanionWindowValue.expiryText(date, now: now, locale: locale)
                     : MetricFormatters.formatCountdown(until: date, now: now, locale: locale))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
    }
}

private struct QuotaRows: View {
    let snapshot: CompanionSnapshot
    let isStale: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                let ring = snapshot.ring(for: family)
                HStack(spacing: 3) {
                    Text(family.displayName(locale: locale))
                    Spacer(minLength: 0)
                    if let symbol = ring?.alertLevel.symbolName {
                        Image(systemName: symbol).font(.caption2).imageScale(.small)
                    }
                    Text(MetricFormatters.formatPercent(ring?.remainingFraction))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .layoutPriority(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WidgetAccessibility(locale: locale).quota(
                    family, fraction: ring?.remainingFraction, isStale: isStale
                ))
                .accessibilityValue(Text("widget.quota.low"), isEnabled: ring?.alertLevel.symbolName != nil)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .opacity(isStale ? 0.8 : 1)
    }
}

#if os(iOS)
private struct CircularQuotaView: View {
    let ring: CompanionRing
    let isStale: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        let name = ring.family.displayName(locale: locale)
        let percent = MetricFormatters.formatPercent(ring.remainingFraction)
        Group {
            if isStale {
                VStack(spacing: 1) {
                    Label(name, systemImage: "clock.fill").font(.caption2)
                    Text(percent).font(QuotaStyle.number(.headline))
                }
                .padding(.horizontal, 8)
            } else {
                Gauge(value: QuotaFraction.clamped(ring.remainingFraction)) {
                    Text(name)
                } currentValueLabel: {
                    Text(percent)
                }
                .gaugeStyle(.accessoryCircular)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetAccessibility(locale: locale).quota(
            ring.family, fraction: ring.remainingFraction, lowest: true, isStale: isStale
        ))
    }
}

private struct RectangularQuotaView: View {
    let snapshot: CompanionSnapshot
    let isStale: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isStale {
                Image(systemName: "clock.fill").font(.caption).accessibilityHidden(true)
            }
            QuotaRows(snapshot: snapshot, isStale: isStale)
                .font(.callout)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

private struct InlineQuotaView: View {
    let snapshot: CompanionSnapshot
    let lowest: CompanionRing
    let isStale: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        let labels = WidgetAccessibility(locale: locale)
        ViewThatFits {
            inlineLabel(
                CompanionModelFamily.ringFamilies
                    .map { "\($0.displayName(locale: locale)) \(MetricFormatters.formatPercent(snapshot.ring(for: $0)?.remainingFraction))" }
                    .joined(separator: " · ")
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(labels.stale(
                CompanionModelFamily.ringFamilies
                    .map { labels.quota($0, fraction: snapshot.ring(for: $0)?.remainingFraction) }
                    .joined(separator: " · "),
                when: isStale
            ))
            inlineLabel(AppLocalization.format(
                "widget.quota.inline.lowest", bundle: .main, locale: locale,
                lowest.family.displayName(locale: locale), MetricFormatters.formatPercent(lowest.remainingFraction)
            ))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(labels.quota(
                lowest.family, fraction: lowest.remainingFraction, lowest: true, isStale: isStale
            ))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    @ViewBuilder
    private func inlineLabel(_ text: String) -> some View {
        if isStale {
            Label(text, systemImage: "clock.fill")
        } else {
            Text(text)
        }
    }
}
#endif

struct NotSyncedView: View {
    let family: WidgetFamily

    var body: some View {
        switch family {
        #if os(iOS)
        case .accessoryInline:
            Text("widget.not_synced.inline").dynamicTypeSize(...DynamicTypeSize.xxLarge)
        case .accessoryCircular:
            Image(systemName: "icloud.slash")
                .font(.title2)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityLabel(Text("widget.not_synced.inline"))
        case .accessoryRectangular:
            Label("widget.not_synced.inline", systemImage: "icloud.slash")
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        #endif
        default:
            VStack(spacing: 6) {
                #if os(macOS)
                Image(systemName: "macwindow").accessibilityHidden(true)
                Text("widget.not_synced.local").font(.headline)
                #else
                Image(systemName: "icloud.slash").accessibilityHidden(true)
                Text("widget.not_synced.title").font(.headline)
                #endif
                Text("widget.not_synced.subtitle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .font(.title2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
}
