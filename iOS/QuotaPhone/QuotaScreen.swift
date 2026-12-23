import QuotaDesign
import QuotaShared
import SwiftUI

struct QuotaScreen: View {
    let store: CompanionStore

    var body: some View {
        SnapshotScreen(title: "phone.quota.title", store: store, freshnessMetric: .quota) { snapshot, now in
            let hasRings = snapshot.lowestRing != nil
            let hasReadings = snapshot.groups.contains { group in
                group.accounts.contains { account in
                    account.windows.contains { $0.value != nil || $0.remainingFraction != nil || $0.isDisabled }
                }
            }
            if hasRings || !hasReadings {
                FamilyRingsCard(snapshot: snapshot, hasRings: hasRings)
            }
            ForEach(snapshot.groups.filter { !$0.accounts.isEmpty }, id: \.group) { group in
                if group.group == .other {
                    let sections = QuotaService.sections(for: group.accounts, service: \.displayedService)
                    ForEach(sections, id: \.service) { section in
                        AccountGroupSection(
                            group: CompanionAccountGroup(group: .other, accounts: section.accounts),
                            now: now,
                            service: section.service == .other ? nil : section.service
                        )
                    }
                } else {
                    AccountGroupSection(group: group, now: now)
                }
            }
        }
    }
}

private struct FamilyRingsCard: View {
    let snapshot: CompanionSnapshot
    let hasRings: Bool
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(hasRings ? "phone.quota.remaining_title" : "phone.quota.account.empty")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if size >= .xxLarge {
                ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                    let ring = snapshot.ring(for: family)
                    let dual = ring?.dualLayerRemaining
                    let values = if let dual {
                        [
                            "\(CompanionWindowKind.fiveHour.localizedLabel(fallback: "", locale: locale)) \(MetricFormatters.formatPercent(dual.fiveHour))",
                            "\(CompanionWindowKind.weekly.localizedLabel(fallback: "", locale: locale)) \(MetricFormatters.formatPercent(dual.weekly))"
                        ]
                    } else {
                        [MetricFormatters.formatPercent(ring?.remainingFraction)]
                    }
                    let accessibilityValueText: String = if let dual {
                        AppLocalization.format(
                            "phone.quota.ring.accessibility.dual",
                            bundle: .main,
                            locale: locale,
                            MetricFormatters.formatPercent(dual.fiveHour),
                            MetricFormatters.formatPercent(dual.weekly)
                        )
                    } else {
                        AppLocalization.format(
                            "phone.quota.ring.accessibility.single",
                            bundle: .main,
                            locale: locale,
                            MetricFormatters.formatPercent(ring?.remainingFraction)
                        )
                    }
                    let alert = ring?.alertLevel ?? .none
                    let familyName = family.displayName(locale: locale)
                    let lowSuffix = alert == .none ? "" : AppLocalization.string("phone.quota.ring.accessibility.low_suffix", bundle: .main, locale: locale)
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            QuotaDial(
                                fraction: dual?.fiveHour ?? ring?.remainingFraction,
                                innerFraction: dual?.weekly,
                                tint: family.color
                            )
                            .frame(width: 36, height: 36)
                            Text(familyName)
                            Spacer(minLength: 2)
                            if let symbol = ring?.alertLevel.symbolName {
                                Image(systemName: symbol).foregroundStyle(ring?.alertLevel.color ?? .secondary)
                            }
                            Text(values.joined(separator: " · "))
                                .font(QuotaStyle.number(.headline))
                                .fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                QuotaDial(
                                    fraction: dual?.fiveHour ?? ring?.remainingFraction,
                                    innerFraction: dual?.weekly,
                                    tint: family.color
                                )
                                .frame(width: 36, height: 36)
                                Text(familyName)
                                Spacer(minLength: 2)
                                if let symbol = ring?.alertLevel.symbolName {
                                    Image(systemName: symbol).foregroundStyle(ring?.alertLevel.color ?? .secondary)
                                }
                            }
                            ViewThatFits(in: .horizontal) {
                                Text(values.joined(separator: " · ")).fixedSize()
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(values, id: \.self) { value in
                                        Text(value).lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                }
                            }
                            .font(QuotaStyle.number(.headline))
                            .padding(.leading, 44)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(familyName)
                    .accessibilityValue("\(accessibilityValueText)\(lowSuffix)")
                }
            } else {
                HStack(spacing: 12) {
                    ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                        let ring = snapshot.ring(for: family)
                        let dual = ring?.dualLayerRemaining
                        QuotaInstrument(
                            family: family,
                            fraction: ring?.remainingFraction,
                            fiveHourFraction: dual?.fiveHour,
                            weeklyFraction: dual?.weekly,
                            alert: ring?.alertLevel ?? .none
                        )
                        .frame(maxWidth: 120)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .cardSurface(vertical: 20)
    }
}

private struct AccountGroupSection: View {
    let group: CompanionAccountGroup
    let now: Date
    var service: QuotaService? = nil
    @State private var expanded = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : QuotaStyle.transition) { expanded.toggle() }
            } label: {
                HStack(spacing: 9) {
                    ProviderIcon(provider: group.group, service: service)
                    Text(service?.displayName(locale: locale) ?? group.group.displayName(locale: locale))
                        .font(.headline)
                    Text(group.accounts.count.formatted(.number.locale(locale)))
                        .font(QuotaStyle.number(.subheadline))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if !expanded, let symbol = group.accounts.flatMap(\.windows).map(\.alertLevel).max()?.symbolName {
                        Image(systemName: symbol).foregroundStyle(.orange)
                    }
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                }
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(expanded ? LocalizedStringKey("phone.accessibility.expanded") : LocalizedStringKey("phone.accessibility.collapsed")))
            .sensoryFeedback(.selection, trigger: expanded)
            if expanded {
                ForEach(group.accounts) { account in
                    Divider()
                    AccountRow(
                        account: account, tint: service?.color ?? group.group.family.color, now: now,
                        singleServiceAccount: service != nil && group.accounts.count == 1
                    )
                }
            }
        }
        .cardSurface(vertical: 2)
    }
}

private struct ProviderIcon: View {
    let provider: CompanionProviderGroup
    let service: QuotaService?
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 30

    private var edge: CGFloat { min(size, 42) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: edge * 0.24, style: .continuous)
        mark
            .frame(width: edge, height: edge)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black.opacity(0.09), lineWidth: 0.5))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var mark: some View {
        switch provider {
        case .codex:
            Image(.providerCodex).resizable()
        case .claude:
            Image(.providerClaude).resizable()
                .padding(edge * 0.13)
                .background(Color(red: 0.85, green: 0.47, blue: 0.34))
        case .antigravity:
            Image(.providerAntigravity).resizable()
                .padding(edge * 0.11)
                .background(.white)
        case .other:
            QuotaServiceMark(service ?? .other, size: edge * 0.73)
                .frame(width: edge, height: edge)
                .background((service ?? .other).color.opacity(0.09))
        }
    }
}

private struct AccountRow: View {
    let account: CompanionAccount
    let tint: Color
    let now: Date
    let singleServiceAccount: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !compact {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        identity
                        Spacer(minLength: 2)
                        tags
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        identity
                        tags
                    }
                }
            }
            if account.windows.isEmpty {
                Text("phone.quota.account.empty")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(account.windows.enumerated()), id: \.offset) { _, window in
                WindowRow(window: window, tint: window.isDisplayOnly == true ? .secondary : tint, now: now)
            }
        }
        .padding(.vertical, 14)
    }

    private var compact: Bool {
        guard singleServiceAccount, let service = account.quotaService, !account.isStarred,
              account.status == .normal, account.planTitle == nil, account.poolLabel == nil,
              account.slotTag == nil, !account.windows.isEmpty else { return false }
        return [service.title, service.title + " API"].contains(account.name)
    }

    private var identity: some View {
        HStack(spacing: 6) {
            if account.isStarred {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(.orange).accessibilityLabel(Text("phone.quota.account.starred"))
            }
            Text(account.localizedName(locale: locale)).font(.body.weight(.semibold))
            StatusTag(status: account.status)
        }
    }

    private var tags: some View {
        HStack(spacing: 6) {
            ForEach(Array([account.localizedSlotTag(locale: locale), account.localizedPoolLabel(locale: locale)].compactMap { $0 }.enumerated()), id: \.offset) { _, tag in
                Text(tag).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            if let title = account.planTitle {
                PlanBadge(title: title, level: account.planLevel)
            }
        }
    }
}

private struct PlanBadge: View {
    let title: String
    let level: CompanionPlanLevel?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale

    var body: some View {
        let gradient = LinearGradient(colors: tints, startPoint: .leading, endPoint: .trailing)
        Text(title)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(isTinted ? AnyShapeStyle(gradient) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(gradient.opacity(fillOpacity)))
            .overlay(Capsule().strokeBorder(gradient.opacity(isTinted ? 0.3 : 0.15), lineWidth: 0.5))
            .accessibilityLabel(AppLocalization.format("phone.quota.plan.accessibility", bundle: .main, locale: locale, title))
    }

    private var isTinted: Bool {
        level == .top || level == .middle
    }

    private var tints: [Color] {
        switch level {
        case .top: [.indigo, .purple]
        case .middle: [.blue, .blue]
        case .entry, nil: [.primary, .primary]
        }
    }

    private var fillOpacity: Double {
        guard isTinted else {
            return 0.05
        }
        return colorScheme == .dark ? 0.22 : 0.12
    }
}

private struct StatusTag: View {
    let status: CompanionAccountStatus

    var body: some View {
        if let details {
            Text(details.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(details.color)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(details.color.opacity(0.14)))
        }
    }

    private var details: (title: LocalizedStringKey, color: Color)? {
        switch status {
        case .normal: nil
        case .needsReauth: ("phone.quota.status.signed_out", .red)
        case .paused: ("phone.quota.status.paused", .orange)
        case .abnormal: ("phone.quota.status.issue", .orange)
        }
    }
}

private struct WindowRow: View {
    let window: CompanionWindow
    let tint: Color
    let now: Date
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.locale) private var locale

    var body: some View {
        let label = window.localizedLabel(locale: locale)
        let stacked = size.isAccessibilitySize || (window.value == nil && label.count > 6)
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 42, alignment: .leading)
            let metrics = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 10))
            metrics {
                if let value = window.value {
                    if !size.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(value.displayText(locale: locale, label: window.label))
                        .font(QuotaStyle.number(.subheadline))
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                } else if window.isDisabled {
                    Text("phone.quota.window.locked")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                    if !size.isAccessibilitySize { Spacer(minLength: 0) }
                } else {
                    QuotaBar(fraction: window.remainingFraction, tint: tint, height: 7)
                        .frame(minWidth: 45)
                    HStack(spacing: 5) {
                        if let symbol = window.alertLevel.symbolName {
                            Image(systemName: symbol)
                                .font(.caption)
                                .foregroundStyle(window.alertLevel.color ?? .secondary)
                        }
                        Text(MetricFormatters.formatPercent(window.remainingFraction))
                            .font(QuotaStyle.number(.subheadline))
                            .foregroundStyle(window.alertLevel.color ?? .primary)
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                    .fixedSize()
                }
                if let reset = window.resetsAt {
                    Text(window.isExpiry == true
                         ? CompanionWindowValue.expiryText(reset, now: now, locale: locale)
                         : MetricFormatters.formatCountdown(until: reset, now: now, locale: locale))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: 60, alignment: .trailing)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
