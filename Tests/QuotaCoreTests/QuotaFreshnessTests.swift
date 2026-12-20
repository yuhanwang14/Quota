import Foundation
import QuotaShared
import Testing
@testable import QuotaCore

@Suite("Visible quota freshness")
struct QuotaFreshnessTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func gemini(_ id: String) -> QuotaAccount {
        QuotaAccount(
            id: "agy:\(id)", source: .agy, provider: .antigravity,
            accountKind: .modelGroup, displayName: id, poolKind: .gemini, isActive: true,
            primaryWindows: [
                QuotaWindow(id: "week", label: "week", kind: .weekly, metric: .utilization(usedFraction: 0.2))
            ]
        )
    }

    private func project(_ state: CoordinatorSnapshot, disabled: Set<DataSourceKind> = []) -> CompanionSnapshot {
        var preferences = UserPreferences()
        preferences.disabledSources = disabled
        return CompanionSnapshotProjector.project(
            snapshot: state, preferences: preferences, usageReports: [:], now: now, timeZone: .gmt
        )
    }

    @Test func oneSuccessfulProviderDoesNotRenewAnother() throws {
        let data = Data(#"{"accounts":[{"provider":"openai","id":"fixture","active":true,"quota":{"weeklyPercent":50}}]}"#.utf8)
        let ocx = try #require(try OcxQuotaMapper.map(jsonData: data).first)
        let old = now.addingTimeInterval(-5400)
        let recent = now.addingTimeInterval(-60)
        var state = CoordinatorSnapshot(
            ocxAccounts: .init(value: [ocx], fetchedAt: old, lastError: .timeout(seconds: 20)),
            agyAccounts: .init(value: [gemini("main")], fetchedAt: recent)
        )
        #expect(state.lastQuotaUpdatedAt == old)
        #expect(project(state).quotaUpdatedAt == old)
        #expect(project(state).isQuotaStale(now: now))
        #expect(project(state, disabled: [.ocx]).quotaUpdatedAt == recent)
        state.sourceAvailability.availability[.ocx] = .disabled
        #expect(state.lastQuotaUpdatedAt == recent)
        #expect(!project(state).isQuotaStale(now: now))
        state.sourceAvailability.agyQuotaToolInstalled = false
        #expect(state.lastQuotaUpdatedAt == nil)
    }

    @Test func separateAccountsKeepTheirAgeButShareAPollingInterval() {
        let old = now.addingTimeInterval(-5400)
        var state = CoordinatorSnapshot(
            agyAccounts: .init(value: [gemini("main")], fetchedAt: now),
            agyExtraAccounts: ["alt": .init(value: [gemini("alt")], fetchedAt: old, lastError: .timeout(seconds: 12))]
        )
        #expect(state.lastQuotaUpdatedAt == old)
        #expect(state.mergedAgyAccounts.fetchedAt == old)
        #expect(state.agyPollingState.fetchedAt == now)
        #expect(project(state).isQuotaStale(now: now))
        state.agyExtraAccounts["alt"]?.value = []
        #expect(state.lastQuotaUpdatedAt == now)
        #expect(state.mergedAgyAccounts.fetchedAt == now)
        #expect(project(state).quotaUpdatedAt == now)
    }
}
