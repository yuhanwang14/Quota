import QuotaDesign
import QuotaShared
import SwiftUI

struct QuotaScreen: View {
    let store: CompanionStore

    var body: some View {
        SnapshotScreen(title: "额度", store: store, freshnessMetric: .quota) { snapshot, now in
            FamilyRingsCard(snapshot: snapshot, now: now)
            ForEach(snapshot.groups.filter { !$0.accounts.isEmpty }, id: \.group) { group in
                AccountGroupSection(group: group, now: now)
            }
        }
    }
}

private struct FamilyRingsCard: View {
    let snapshot: CompanionSnapshot
    let now: Date
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("剩余额度").font(.headline)
                Spacer()
                if let date = snapshot.quotaUpdatedAt {
                    let stale = now.timeIntervalSince(date) >= CompanionSnapshot.staleAge
                    Label {
                        if stale {
                            Text(MetricFormatters.formatRelativeAge(since: date, now: now))
                        } else {
                            Text(date, format: .dateTime.hour().minute())
                        }
                    } icon: {
                        Image(systemName: stale ? "clock.badge.exclamationmark" : "clock")
                    }
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(stale ? Color.orange : .secondary)
                }
            }
            if size >= .xxLarge {
                ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                    let ring = snapshot.ring(for: family)
                    let dual = ring?.dualLayerRemaining
                    let valueText: String = if let dual {
                        "5h \(MetricFormatters.formatPercent(dual.fiveHour)) · 周 \(MetricFormatters.formatPercent(dual.weekly))"
                    } else {
                        MetricFormatters.formatPercent(ring?.remainingFraction)
                    }
                    let accessibilityValueText: String = if let dual {
                        "5 小时剩余 \(MetricFormatters.formatPercent(dual.fiveHour))，每周剩余 \(MetricFormatters.formatPercent(dual.weekly))"
                    } else {
                        "剩余 \(MetricFormatters.formatPercent(ring?.remainingFraction))"
                    }
                    let alert = ring?.alertLevel ?? .none
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            QuotaDial(
                                fraction: dual?.fiveHour ?? ring?.remainingFraction,
                                innerFraction: dual?.weekly,
                                tint: family.color
                            )
                            .frame(width: 36, height: 36)
                            Text(family.displayName)
                            Spacer(minLength: 2)
                            if let symbol = ring?.alertLevel.symbolName {
                                Image(systemName: symbol).foregroundStyle(ring?.alertLevel.color ?? .secondary)
                            }
                            Text(valueText)
                                .font(QuotaStyle.number(.headline))
                                .lineLimit(1)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                QuotaDial(
                                    fraction: dual?.fiveHour ?? ring?.remainingFraction,
                                    innerFraction: dual?.weekly,
                                    tint: family.color
                                )
                                .frame(width: 36, height: 36)
                                Text(family.displayName)
                                Spacer(minLength: 2)
                                if let symbol = ring?.alertLevel.symbolName {
                                    Image(systemName: symbol).foregroundStyle(ring?.alertLevel.color ?? .secondary)
                                }
                            }
                            Text(valueText)
                                .font(QuotaStyle.number(.headline))
                                .padding(.leading, 44)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(family.displayName)
                    .accessibilityValue("\(accessibilityValueText)\(alert == .none ? "" : "，额度不足")")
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
    @State private var expanded = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : QuotaStyle.transition) { expanded.toggle() }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: group.group.symbolName)
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(group.group.family.color)
                        .background(group.group.family.color.opacity(0.12), in: .circle)
                    Text(group.group.displayName).font(.headline)
                    Text(group.accounts.count.formatted())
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
            .accessibilityValue(expanded ? "已展开" : "已收起")
            .sensoryFeedback(.selection, trigger: expanded)
            if expanded {
                ForEach(group.accounts) { account in
                    Divider()
                    AccountRow(account: account, tint: group.group.family.color, now: now)
                }
            }
        }
        .cardSurface(vertical: 2)
    }
}

private extension CompanionProviderGroup {
    var symbolName: String {
        switch self {
        case .codex: "terminal"
        case .claude: "sparkle"
        case .antigravity: "atom"
        case .other: "square.stack.3d.up"
        }
    }
}

private struct AccountRow: View {
    let account: CompanionAccount
    let tint: Color
    let now: Date
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
            if account.windows.isEmpty {
                Text("暂无额度数据")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(account.windows.enumerated()), id: \.offset) { _, window in
                WindowRow(window: window, tint: tint, now: now)
            }
        }
        .padding(.vertical, 14)
    }

    private var identity: some View {
        HStack(spacing: 6) {
            if account.isStarred {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(.orange).accessibilityLabel("已关注")
            }
            Text(account.name).font(.body.weight(.semibold))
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
            .accessibilityLabel("套餐 \(title)")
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

    private var details: (title: String, color: Color)? {
        switch status {
        case .normal: nil
        case .needsReauth: ("需重登", .red)
        case .paused: ("已暂停", .orange)
        case .abnormal: ("异常", .orange)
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
        let alertColor = window.alertLevel.color
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(window.localizedLabel(locale: locale))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(minWidth: 26, alignment: .leading)
            if window.isDisabled {
                Text("已锁定")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                Spacer(minLength: 0)
            } else {
                QuotaBar(fraction: window.remainingFraction, tint: tint, height: 7)
                if let symbol = window.alertLevel.symbolName {
                    Image(systemName: symbol)
                        .font(.caption)
                        .foregroundStyle(alertColor ?? .secondary)
                }
                Text(MetricFormatters.formatPercent(window.remainingFraction))
                    .font(QuotaStyle.number(.subheadline))
                    .foregroundStyle(alertColor ?? .primary)
                    .frame(minWidth: 44, alignment: .trailing)
            }
            Text(MetricFormatters.formatCountdown(until: window.resetsAt, now: now))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(minWidth: 60, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
