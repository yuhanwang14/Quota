import Foundation
import Testing
@testable import QuotaCore

@Suite("Usage presentation")
struct UsagePresentationTests {
    @Test @MainActor
    func openingUsageDetailsCarriesThePanelSelectionAndClearsOldFilters() {
        let preferences = UserPreferences(disabledSources: Set(DataSourceKind.allCases))
        let details = DetailDiagnosticsCoordinator(coordinator: RefreshCoordinator(preferences: preferences))
        details.detailOverviewSourceFilter = .claude
        let revision = details.overviewRevision
        details.showPanelUsage(range: .today, family: .gpt)
        #expect(details.overviewRevision == revision + 1)
        #expect(details.detailOverviewRange == .today)
        #expect(details.detailOverviewSourceFilter == .all)
        #expect(details.overviewModelFamily == .gpt)

        details.showPanelUsage(range: .all, family: nil)
        #expect(details.overviewRevision == revision + 2)
        #expect(details.detailOverviewRange == .all)
        #expect(details.overviewModelFamily == nil)
    }

    private func probed(_ installed: DataSourceKind..., quota: Bool = true, history: Bool = true) -> CoordinatorSnapshot {
        CoordinatorSnapshot(
            sourceAvailability: SourceInstallationState(
                availability: Dictionary(uniqueKeysWithValues: DataSourceKind.allCases.map {
                    ($0, installed.contains($0) ? .installed : .notInstalled)
                }),
                agyQuotaToolInstalled: quota,
                agyHistoryRootInstalled: history
            ),
            hasProbedSourceAvailability: true
        )
    }

    @Test("A first probe never invents a setup problem")
    func noSources() {
        #expect(CoordinatorSnapshot().usageSourceAccess == .checking)
        var empty = probed()
        #expect(empty.usageSourceAccess == .unavailable(disabled: false))
        empty.sourceAvailability.availability[.claude] = .disabled
        #expect(empty.usageSourceAccess == .unavailable(disabled: true))
    }

    @Test("Launch chooses a useful destination for quota, activity and history installations")
    func routes() {
        #expect(probed(.agy, history: false).usageSourceAccess == .quotaOnly)
        #expect(probed(.agy, history: false).preferredPanelTab == .quota)
        #expect(probed(.agy, quota: false).preferredPanelTab == .usage)
        #expect(probed(.agy, quota: false).usageSourceAccess == .ready)
        #expect(probed(.cursor).usageSourceAccess == .activityOnly)
        #expect(probed(.cursor).preferredPanelTab == .usage)
        #expect(probed(.claude, .codex).preferredPanelTab == .usage)
        #expect(probed(.claude, .ocx).preferredPanelTab == .quota)
        var local = probed()
        local.localModel = LocalModelSnapshot(
            history: LocalModelHistory(days: [:], timeZone: .gmt), updatedAt: .distantPast
        )
        #expect(local.usageSourceAccess == .ready)
        #expect(local.preferredPanelTab == .usage)
    }

    @Test("Errors, probes and an empty period never share an empty state")
    func emptyPeriod() {
        var snapshot = probed(.claude, .ocx)
        snapshot.claudeHistory.isRefreshing = true
        #expect(snapshot.emptyUsageState(for: .today, filter: .all) == .loading)
        #expect(snapshot.emptyUsageState(for: .today, filter: .ocx) == .noActivity)
        snapshot.ocxUsageToday.lastError = .timeout(seconds: 15)
        #expect(snapshot.emptyUsageState(for: .today, filter: .all) == .reportedFailure)
        #expect(snapshot.emptyUsageState(for: .sevenDays, filter: .all) == .loading)
        snapshot.claudeHistory = .init(lastError: .fileMissing)
        #expect(snapshot.emptyUsageState(for: .all, filter: .all) == .noActivity)
        snapshot.sourceAvailability.availability[.ocx] = .disabled
        #expect(snapshot.emptyUsageState(for: .today, filter: .all) == .noActivity)
    }

    @Test("Compact tables keep complete leading columns and move remaining metrics into details")
    func columns() {
        let cases: [(CGFloat, [UsageTableColumn])] = [
            (420, [.name, .tokens, .price]),
            (540, [.name, .tokens, .price, .requests]),
            (559, [.name, .tokens, .price, .requests]),
            (560, [.name, .tokens, .price, .requests, .split]),
            (719, [.name, .tokens, .price, .requests, .split, .speed]),
            (720, UsageTableColumn.allCases),
            (724, UsageTableColumn.allCases),
            (1_080, UsageTableColumn.allCases)
        ]
        for (width, expected) in cases {
            let layout = UsageTableLayout(width: width, columns: UsageTableColumn.allCases)
            #expect(layout.columns == expected)
            #expect(layout.columns + layout.overflow == UsageTableColumn.allCases)
            #expect(layout.moreWidth == (layout.overflow.isEmpty ? 0 : 40))
            #expect(layout.width(for: .name) >= 146)
            let total = layout.columns.reduce(layout.moreWidth) { $0 + layout.width(for: $1) }
            #expect(abs(total - width) < 0.01)
            for hidden in layout.overflow {
                #expect(layout.width(for: hidden) == 0)
            }
        }
    }

    @Test("The wide layout retains the reference proportions and sparse tables use all available space")
    func columnProportions() {
        let wide = UsageTableLayout(width: 1_080, columns: UsageTableColumn.allCases)
        #expect(wide.width(for: .name) == 256)
        #expect(wide.width(for: .tokens) == 138)
        #expect(wide.width(for: .price) == 150)
        #expect(wide.width(for: .cache) == 175)
        let apps = UsageTableLayout(width: 540, columns: [.name, .tokens, .price, .requests])
        #expect(apps.overflow.isEmpty)
        #expect(apps.moreWidth == 0)
        #expect(apps.width(for: .speed) == 0)
        let appWidth = apps.columns.reduce(CGFloat.zero) { $0 + apps.width(for: $1) }
        #expect(abs(appWidth - 540) < 0.01)
        let initial = UsageTableLayout(width: 0, columns: UsageTableColumn.allCases)
        #expect(initial.columns == [.name])
        #expect(initial.width(for: .name) < 0.01)
        #expect(initial.moreWidth == 0)
    }

    @Test("Token columns use the same compact units in every language", arguments: ["en", "zh-Hans", "zh-CN"])
    func tableTokenUnits(language: String) {
        let metrics = UsageTableMetrics(locale: Locale(identifier: language))
        #expect(metrics.tokens(0) == "0")
        #expect(metrics.tokens(7_500) == "7,500")
        #expect(metrics.tokens(32_400) == "32.4K")
        #expect(metrics.tokens(999_999) == "1.00M")
        #expect(metrics.tokens(22_960_000) == "23.0M")
        #expect(metrics.tokens(100_000_000) == "100M")
        #expect(metrics.tokens(2_310_000_000) == "2.31B")
    }

    @Test("Shares preserve small contributions and never round a partial total up to 100%")
    func tableShare() {
        let metrics = UsageTableMetrics(locale: Locale(identifier: "en"))
        #expect(metrics.share(0) == "0%")
        #expect(metrics.share(0.000001) == "<0.01%")
        #expect(metrics.share(0.0042) == "0.42%")
        #expect(metrics.share(0.361) == "36%")
        #expect(metrics.share(0.9999) == "99%")
        #expect(metrics.share(1) == "100%")
    }

    @Test("Exact, estimated, free and missing amounts remain distinct")
    func tablePrices() {
        let metrics = UsageTableMetrics(locale: Locale(identifier: "en"))
        #expect(metrics.price(27.1376, exact: true) == "$27.1376")
        #expect(metrics.price(27.1376, exact: false) == "~$27.1376")
        #expect(metrics.price(2_004.635, exact: false) == "~$2,004.6350")
        #expect(metrics.price(0, exact: true) == "$0.00")
        #expect(metrics.price(nil, exact: false) == "—")
    }

    @Test("Activity inspection skips grid padding, includes empty days, and stays in bounds")
    func calendarInspection() {
        let cells = (0...6).map { index in
            OverviewHeatmapCell(id: String(index), date: "day-\(index)", inWindow: (1...4).contains(index), level: 0, dayPoint: nil)
        }
        let model = OverviewHeatmapModel(
            weeks: [OverviewHeatmapWeek(id: 0, cells: cells)], monthLabels: [], visibleTotalTokens: 0
        )
        #expect(model.adjacentDay(to: nil, step: -1)?.date == "day-4")
        #expect(model.adjacentDay(to: nil, step: 1)?.date == "day-1")
        #expect(model.adjacentDay(to: "day-1", step: -1)?.date == "day-1")
        #expect(model.adjacentDay(to: "day-2", step: 1)?.date == "day-3")
        #expect(model.adjacentDay(to: "day-4", step: 1)?.date == "day-4")
        #expect(model.adjacentDay(to: "yesterday", step: -1)?.totalTokens == 0)
        #expect(ActivitySelection.adjacent(in: [PanelWeeklyBucket](), selected: nil, step: -1) == nil)
    }
}
