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

    @Test("Compact tables keep only optional columns that can fit")
    func columns() {
        let full = BreakdownColumnVisibility(showRequests: true, showMeasuredRequests: true, showThroughput: true)
        #expect(full.fitting(width: 900) == full)
        #expect(!full.fitting(width: 564).showRequests)
        let medium = full.fitting(width: 724)
        #expect(medium.showRequests && medium.showCacheHitRate)
        #expect(!medium.showThroughput && !medium.showMeasuredRequests)
        let compact = full.fitting(width: 420)
        #expect(!compact.showRequests && !compact.showCacheHitRate)
        #expect(compact.fitting(width: 900) == compact)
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
