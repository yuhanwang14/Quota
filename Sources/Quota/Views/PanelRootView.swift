import AppKit
import QuotaCore
import SwiftUI

struct PanelRootView: View {
    let store: AppStore
    let onIdealHeightChange: (CGFloat) -> Void
    let onMoreButtonClick: (NSView?) -> Void

    @Namespace private var tabNamespace
    @State private var headerHeight: CGFloat = 54
    @State private var bodyHeight: CGFloat = 380
    @State private var footerHeight: CGFloat = 37
    @State private var moreAnchorView: NSView?

    var body: some View {
        VStack(spacing: 0) {
            tabHeader
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newValue in
                    headerHeight = newValue
                }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    activeTabBody(proxy)
                        .id(store.selectedTab)
                        .padding(.horizontal, PanelMetrics.outerPadding)
                        .padding(.top, 4)
                        .padding(.bottom, PanelMetrics.outerPadding)
                        .frame(width: PanelMetrics.panelWidth, alignment: .topLeading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newValue in
                            bodyHeight = newValue
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footerBar
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newValue in
                    footerHeight = newValue
                }
        }
        .frame(width: PanelMetrics.panelWidth)
        .background(Color.clear)
        .environment(\.locale, store.locale)
        .offset(y: store.panelContentOffsetY)
        .onChange(of: headerHeight + bodyHeight + footerHeight) { _, total in
            onIdealHeightChange(total)
        }
        .onAppear {
            onIdealHeightChange(headerHeight + bodyHeight + footerHeight)
        }
    }

    private var tabHeader: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(PanelTabKind.allCases, id: \.self) { tab in
                    let isSelected = store.selectedTab == tab
                    Button {
                        if store.reduceMotion {
                            store.selectTab(tab)
                        } else {
                            withAnimation(.spring(response: 0.25, dampingFraction: 1)) {
                                store.selectTab(tab)
                            }
                        }
                    } label: {
                        tabTitleText(for: tab)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .contentShape(Capsule(style: .continuous))
                            .glassEffect(isSelected ? .regular.interactive() : .identity, in: .capsule)
                            .glassEffectID(isSelected ? "selectedTab" : tab.rawValue, in: tabNamespace)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tab-\(tab.rawValue)")
                    .accessibilityLabel(tabTitleText(for: tab))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        }
        .padding(.horizontal, PanelMetrics.outerPadding)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    private func tabTitleText(for tab: PanelTabKind) -> Text {
        switch tab {
        case .quota:
            Text("panel.tab.quota", bundle: .module)
        case .usage:
            Text("panel.tab.usage", bundle: .module)
        }
    }

    @ViewBuilder
    private func activeTabBody(_ proxy: ScrollViewProxy) -> some View {
        switch store.selectedTab {
        case .quota:
            QuotaTabView(store: store)
        case .usage:
            if store.snapshot.usageSourceAccess == .ready {
                UsageTabView(store: store, scroll: proxy)
            } else {
                SourceAccessCard(store: store)
            }
        }
    }

    private var footerBar: some View {
        VStack(spacing: 0) {
            HairlineDivider()

            HStack(spacing: 6) {
                footerStatusView

                Spacer(minLength: 4)

                detailButton
                refreshButton
                moreButton
            }
            .padding(.horizontal, PanelMetrics.outerPadding)
            .frame(height: PanelMetrics.footerHeight)
        }
    }

    @Environment(\.locale) private var locale

    private var detailButton: some View {
        let isUsage = store.selectedTab == .usage
        let title = isUsage ? "panel.footer.usage_details" : "panel.footer.details"
        return Button {
            store.openPanelDetails()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 11, weight: .medium))
                Text(verbatim: QuotaL10n.string(title, locale: locale))
                    .font(.system(size: 11, weight: .medium))
                    .fixedSize()
            }
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .hoverCard(QuotaL10n.string(isUsage ? title : "panel.footer.details.tooltip", locale: locale))
        .accessibilityLabel(Text(verbatim: QuotaL10n.string(title, locale: locale)))
    }

    @ViewBuilder
    private var footerStatusView: some View {
        if store.isPanelVisible {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                footerStatusContent(now: context.date)
            }
        } else {
            footerStatusContent(now: Date())
        }
    }

    private func footerStatusContent(now: Date) -> some View {
        let updatedAt = activeUpdatedAt()
        let errorTooltip = activeErrorTooltip()
        let isRefreshing = isActiveTabRefreshing()

        return HStack(spacing: 5) {
            if isRefreshing {
                ProgressView()
                    .controlSize(.mini)
            }

            if let updatedAt {
                if now.timeIntervalSince(updatedAt) < 60 {
                    Text("panel.footer.updated_just_now", bundle: .module)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    let age = MetricFormatters.formatRelativeAge(since: updatedAt, now: now, locale: locale)
                    Text(QuotaL10n.resource("panel.footer.updated_age", defaultValue: "Updated \(age)"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } else if isRefreshing {
                Text("panel.footer.updating", bundle: .module)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            } else {
                Text("panel.footer.not_updated", bundle: .module)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            if let errorTooltip {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .hoverCard(errorTooltip)
            }
        }
    }

    @ViewBuilder
    private var refreshButton: some View {
        let cooldownUntil = store.snapshot.deepProbeCooldownUntil
        let isCooling = store.isPanelVisible && (cooldownUntil ?? .distantPast) > Date()

        if isCooling, let cooldownUntil {
            TimelineView(BoundedCooldownSchedule(endDate: cooldownUntil)) { context in
                let remaining = max(0, SaturatingMath.clampedInt(from: ceil(max(0, cooldownUntil.timeIntervalSince(context.date)))))
                Button {
                    let isOption = NSEvent.modifierFlags.contains(.option)
                    store.refreshNow(deepProbe: isOption)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                        if remaining > 0 {
                            Text(verbatim: "\(remaining)s")
                                .font(.system(size: 10, weight: .medium))
                                .monospacedDigit()
                        }
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .hoverCard(remaining > 0
                    ? QuotaL10n.format("panel.footer.refresh.cooldown.tooltip", locale: locale, Int64(remaining))
                    : QuotaL10n.string("panel.footer.refresh.tooltip", locale: locale))
            }
        } else {
            Button {
                let isOption = NSEvent.modifierFlags.contains(.option)
                store.refreshNow(deepProbe: isOption)
            } label: {
                ZStack {
                    Text(verbatim: " ")
                        .font(.system(size: 11, weight: .medium))
                        .hidden()
                        .accessibilityHidden(true)
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .hoverCard(QuotaL10n.string("panel.footer.refresh.tooltip", locale: locale))
            .accessibilityLabel(Text("common.refresh", bundle: .module))
        }
    }

    private var moreButton: some View {
        Button {
            onMoreButtonClick(moreAnchorView)
        } label: {
            ZStack {
                Text(verbatim: " ")
                    .font(.system(size: 11, weight: .medium))
                    .hidden()
                    .accessibilityHidden(true)
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .hidden()
                    .accessibilityHidden(true)
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .medium))
            }
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .background(
            NSViewAnchorCapture { view in
                moreAnchorView = view
            }
        )
        .hoverCard(QuotaL10n.string("common.more_actions", locale: locale))
        .accessibilityLabel(Text("common.more_actions", bundle: .module))
    }

    private func activeUpdatedAt() -> Date? {
        switch store.selectedTab {
        case .quota:
            return store.snapshot.lastQuotaUpdatedAt
        case .usage:
            let range = store.selectedUsageRange
            let targetKey = store.panelOverviewCacheKey(for: range)
            let entry = store.panelOverviewEntry(for: range, expectedKey: targetKey)
            return PanelUsageStatusHelper.updatedAt(
                for: range,
                report: entry?.report,
                snapshot: store.snapshot
            )
        }
    }

    private func isActiveTabRefreshing() -> Bool {
        let range = store.selectedUsageRange
        let targetKey = store.panelOverviewCacheKey(for: range)
        return PanelUsageStatusHelper.isTabRefreshing(
            tab: store.selectedTab,
            range: range,
            isComputingOverview: store.isComputingPanelOverview(for: range, expectedKey: targetKey),
            snapshot: store.snapshot
        )
    }

    private func activeErrorTooltip() -> String? {
        PanelUsageStatusHelper.errorTooltip(
            tab: store.selectedTab,
            range: store.selectedUsageRange,
            snapshot: store.snapshot,
            locale: locale
        ).map { QuotaL10n.localizeSanitized($0, locale: locale) }
    }
}

private struct BoundedCooldownSchedule: TimelineSchedule, Sendable {
    let endDate: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(current: startDate, endDate: endDate)
    }

    struct Entries: Sequence, IteratorProtocol {
        var current: Date
        let endDate: Date

        mutating func next() -> Date? {
            guard current <= endDate.addingTimeInterval(1) else { return nil }
            let entry = current
            current = current.addingTimeInterval(1)
            return entry
        }
    }
}
