import QuotaShared
import SwiftUI

struct QuotaScreen: View {
    let store: CompanionStore

    var body: some View {
        SnapshotScreen(title: "额度", store: store) { snapshot, now in
            FamilyRingsCard(snapshot: snapshot)
            ForEach(snapshot.groups.filter { !$0.accounts.isEmpty }, id: \.group) { group in
                AccountGroupSection(group: group, now: now)
            }
        }
    }
}

private struct FamilyRingsCard: View {
    let snapshot: CompanionSnapshot
    @ScaledMetric(relativeTo: .title3) private var ringDiameter: CGFloat = 88

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(CompanionModelFamily.ringFamilies, id: \.self) { family in
                FamilyRingView(family: family, ring: snapshot.ring(for: family), diameter: min(ringDiameter, 108))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 20)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

private struct FamilyRingView: View {
    let family: CompanionModelFamily
    let ring: CompanionRing?
    let diameter: CGFloat

    var body: some View {
        let percent = MetricFormatters.formatPercent(ring?.remainingFraction)
        let alertColor = ring?.alertLevel.color
        VStack(spacing: 10) {
            ZStack {
                QuotaRing(fraction: ring?.remainingFraction, tint: family.color, lineWidth: diameter * 0.11)
                Text(percent)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(alertColor ?? .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(diameter * 0.18)
            }
            .frame(width: diameter, height: diameter)
            HStack(spacing: 4) {
                if let symbol = ring?.alertLevel.symbolName {
                    Image(systemName: symbol)
                        .foregroundStyle(alertColor ?? .secondary)
                }
                Text(family.displayName)
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(family.displayName) 剩余 \(percent)")
    }
}

private struct AccountGroupSection: View {
    let group: CompanionAccountGroup
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(group.group.displayName, systemImage: group.group.symbolName)
                .font(.headline)
                .padding(.horizontal, 4)
                .padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(Array(group.accounts.enumerated()), id: \.element.id) { index, account in
                    if index > 0 {
                        Divider()
                    }
                    AccountRow(account: account, tint: group.group.family.color, now: now)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if account.isStarred {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityLabel("已关注")
                }
                Text(account.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .layoutPriority(1)
                if let planTitle = account.planTitle {
                    PlanBadge(title: planTitle, level: account.planLevel)
                }
                ForEach([account.slotTag, account.poolLabel].compactMap { $0 }, id: \.self) { tag in
                    Text(tag)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
                Spacer(minLength: 4)
                StatusTag(status: account.status)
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
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        let alertColor = window.alertLevel.color
        HStack(spacing: 10) {
            Text(window.label)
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
                QuotaBar(fraction: window.remainingFraction, tint: alertColor ?? tint)
                if differentiateWithoutColor, let symbol = window.alertLevel.symbolName {
                    Image(systemName: symbol)
                        .font(.caption)
                        .foregroundStyle(alertColor ?? .secondary)
                }
                Text(MetricFormatters.formatPercent(window.remainingFraction))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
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
