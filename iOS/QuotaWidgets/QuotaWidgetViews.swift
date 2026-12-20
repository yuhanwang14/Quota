import QuotaDesign
import QuotaShared
import SwiftUI
import WidgetKit

struct QuotaWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QuotaEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            switch family {
            case .systemLarge:
                DashboardWidget(snapshot: snapshot, now: entry.date)
            case .systemMedium:
                if snapshot.groups.isEmpty {
                    FamilyDashboard(snapshot: snapshot, now: entry.date)
                } else {
                    MediumQuotaView(snapshot: snapshot, now: entry.date)
                }
            #if os(iOS)
            case .accessoryCircular:
                CircularQuotaView(snapshot: snapshot, isStale: snapshot.isQuotaStale(now: entry.date))
            case .accessoryRectangular:
                RectangularQuotaView(snapshot: snapshot, isStale: snapshot.isQuotaStale(now: entry.date))
            case .accessoryInline:
                InlineQuotaView(snapshot: snapshot, isStale: snapshot.isQuotaStale(now: entry.date))
            #endif
            default:
                SmallQuotaView(snapshot: snapshot, now: entry.date)
            }
        } else {
            NotSyncedView(family: family)
        }
    }
}

struct SmallQuotaView: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        let isStale = snapshot.isQuotaStale(now: now)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text("widget.quota.title")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                WidgetFreshness(snapshot: snapshot, now: now)
                if !isStale {
                    alertIcon(font: .subheadline)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                    CompactFamilyRing(family: family, ring: snapshot.ring(for: family))
                }
            }
            .opacity(isStale ? 0.6 : 1)
            Spacer(minLength: 8)
        }
        .overlay(alignment: .bottomTrailing) {
            if isStale {
                alertIcon(font: .caption)
            }
        }
    }

    @ViewBuilder
    private func alertIcon(font: Font) -> some View {
        if let symbol = snapshot.overallAlertLevel.symbolName {
            Image(systemName: symbol)
                .font(font)
                .foregroundStyle(snapshot.overallAlertLevel.color ?? .primary)
        }
    }
}

struct CompactFamilyRing: View {
    let family: CompanionModelFamily
    let ring: CompanionRing?
    @Environment(\.locale) private var locale

    var body: some View {
        let percent = MetricFormatters.formatPercent(ring?.remainingFraction)
        let familyName = family.displayName(locale: locale)
        VStack(spacing: 4) {
            ZStack {
                QuotaRing(fraction: ring?.remainingFraction, tint: family.color, lineWidth: 5)
                Text(percent)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ring?.alertLevel.color ?? .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 7)
            }
            .aspectRatio(1, contentMode: .fit)
            Text(familyName)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("widget.quota.ring.accessibility", bundle: .main, locale: locale, familyName, percent))
    }
}

struct WidgetFreshness: View {
    let snapshot: CompanionSnapshot
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        if let age = snapshot.quotaWidgetFreshnessText(now: now, locale: locale) {
            StaleAgeLabel(age: age, iconColor: .orange, textColor: .primary)
        }
    }
}

struct MediumQuotaView: View {
    let snapshot: CompanionSnapshot
    let now: Date

    var body: some View {
        let windows = snapshot.lowestWindows(limit: 2)
        let isStale = snapshot.isQuotaStale(now: now)
        HStack(spacing: 16) {
            SmallQuotaView(snapshot: snapshot, now: now)
            VStack(alignment: .leading, spacing: 12) {
                if windows.isEmpty {
                    Text("widget.quota.empty_windows")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(windows) { rankedWindow in
                    LowWindowRow(rankedWindow: rankedWindow, now: now)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(isStale ? 0.6 : 1)
        }
    }
}

struct LowWindowRow: View {
    let rankedWindow: RankedWindow
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        let alertColor = rankedWindow.window.alertLevel.color
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let service = rankedWindow.account.displayedService {
                    QuotaServiceMark(service, size: 13)
                }
                Text(rankedWindow.account.localizedName(locale: locale))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text(rankedWindow.window.localizedLabel(locale: locale))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(MetricFormatters.formatPercent(rankedWindow.remainingFraction))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(alertColor ?? .primary)
            }
            QuotaBar(fraction: rankedWindow.remainingFraction, tint: alertColor ?? rankedWindow.account.displayedService?.color ?? rankedWindow.group.family.color, height: 5)
            if let date = rankedWindow.window.resetsAt {
                Text(rankedWindow.window.isExpiry == true
                     ? CompanionWindowValue.expiryText(date, now: now, locale: locale)
                     : MetricFormatters.formatCountdown(until: date, now: now, locale: locale))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#if os(iOS)
struct CircularQuotaView: View {
    let snapshot: CompanionSnapshot
    let isStale: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        let ring = snapshot.lowestRing
        let label = ring?.family.displayName(locale: locale)
            ?? AppLocalization.string("widget.quota.title", bundle: .main, locale: locale)
        Gauge(value: QuotaFraction.clamped(ring?.remainingFraction)) {
            Text(label)
                .minimumScaleFactor(0.5)
        } currentValueLabel: {
            Text(MetricFormatters.formatPercent(ring?.remainingFraction))
        }
        .gaugeStyle(.accessoryCircular)
        .opacity(isStale ? 0.45 : 1)
        .overlay(alignment: .topTrailing) {
            if isStale {
                Image(systemName: "clock.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .accessibilityLabel(Text("widget.accessibility.stale"))
            }
        }
    }
}

struct RectangularQuotaView: View {
    let snapshot: CompanionSnapshot
    let isStale: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                let ring = snapshot.ring(for: family)
                HStack(spacing: 4) {
                    Text(family.displayName(locale: locale))
                    Spacer(minLength: 4)
                    if isStale, family == CompanionModelFamily.ringFamilies.first {
                        Image(systemName: "clock.fill")
                            .font(.caption2)
                            .accessibilityLabel(Text("widget.accessibility.stale"))
                    }
                    if let symbol = ring?.alertLevel.symbolName {
                        Image(systemName: symbol)
                    }
                    Text(MetricFormatters.formatPercent(ring?.remainingFraction))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .opacity(isStale ? 0.5 : 1)
                }
            }
        }
        .font(.callout)
    }
}

struct InlineQuotaView: View {
    let snapshot: CompanionSnapshot
    let isStale: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        ViewThatFits {
            inlineLabel(
                CompanionModelFamily.ringFamilies
                    .map { "\($0.displayName(locale: locale)) \(percent(for: $0))" }
                    .joined(separator: " · ")
            )
            if let lowest = snapshot.lowestRing {
                inlineLabel(
                    AppLocalization.format(
                        "widget.quota.inline.lowest",
                        bundle: .main,
                        locale: locale,
                        lowest.family.displayName(locale: locale),
                        MetricFormatters.formatPercent(lowest.remainingFraction)
                    )
                )
            }
        }
    }

    @ViewBuilder
    private func inlineLabel(_ text: String) -> some View {
        if isStale {
            Label(text, systemImage: "clock.fill")
        } else {
            Text(text)
        }
    }

    private func percent(for family: CompanionModelFamily) -> String {
        MetricFormatters.formatPercent(snapshot.ring(for: family)?.remainingFraction)
    }
}

#endif

struct NotSyncedView: View {
    let family: WidgetFamily

    var body: some View {
        switch family {
        #if os(iOS)
        case .accessoryInline:
            Text("widget.not_synced.inline")
        case .accessoryCircular:
            Image(systemName: "icloud.slash")
                .font(.title2)
        case .accessoryRectangular:
            Label("widget.not_synced.inline", systemImage: "icloud.slash")
        #endif
        default:
            VStack(spacing: 6) {
                Image(systemName: "icloud.slash")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("widget.not_synced.title")
                    .font(.headline)
                Text("widget.not_synced.subtitle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
