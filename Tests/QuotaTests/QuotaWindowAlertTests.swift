import Foundation
import QuotaCore
import SwiftUI
import Testing
@testable import Quota

@Suite("Quota window alerts")
@MainActor
struct QuotaWindowAlertTests {
    private func bar(_ window: QuotaWindow, in account: QuotaAccount) -> QuotaProgressBar {
        QuotaProgressBar(
            metric: window.metric, alertLevel: account.alertLevel(for: window),
            direction: .remaining, autoSwitchUsedThreshold: nil, reduceTransparency: false, brand: .blue
        )
    }

    private func symbol(_ window: QuotaWindow, in account: QuotaAccount, differentiate: Bool = true) -> String? {
        StatusAlertSymbol(
            alertLevel: account.alertLevel(for: window), isAbnormal: account.isAbnormal,
            differentiateWithoutColor: differentiate
        ).symbol?.name
    }

    @Test("A 2% reference beside a healthy primary stays readable without a quota warning")
    func referenceDoesNotAlarm() throws {
        let input = """
        {"accounts":[{"provider":"cursor","id":"local","active":true,
          "quota":{"monthlyPercent":30,"displayWindows":[{"label":"Reference","percent":98}]}}]}
        """
        let account = try #require(try OcxQuotaMapper.map(jsonData: Data(input.utf8)).first)
        let reference = try #require(account.secondaryWindows.first)
        #expect(reference.isDisplayOnly)
        #expect(account.bottleneckRemainingFraction == 0.7)
        #expect(account.activeRemainingFraction(for: reference) == nil)
        #expect(bar(reference, in: account).fillColor == .blue)
        #expect(symbol(reference, in: account) == nil)

        let snapshot = CoordinatorSnapshot(ocxAccounts: .init(value: [account]))
        let prefs = UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: [account.id])
        let companion = CompanionSnapshotProjector.project(
            snapshot: snapshot, preferences: prefs, usageReports: [:], now: Date(timeIntervalSince1970: 1_700_000_000), timeZone: .gmt
        )
        let diagnostic = try #require(companion.groups.first?.accounts.first?.windows.last)
        #expect(diagnostic.remainingFraction == reference.metric.remainingFraction)
        #expect(diagnostic.isDisplayOnly == true)
        #expect(diagnostic.alertLevel == .none)
        #expect(companion.overallAlertLevel == .none)
    }

    @Test("Differentiate Without Color distinguishes live limits from account problems")
    func unavailableAndLiveWindows() {
        let low = QuotaWindow(id: "week", label: "Week", kind: .weekly, metric: .utilization(usedFraction: 0.8))
        let exhausted = QuotaWindow(id: "month", label: "Month", kind: .monthly, metric: .utilization(usedFraction: 1))
        func account(unavailable: Bool) -> QuotaAccount {
            QuotaAccount(
                id: "ocx:cursor:sample", source: .ocx, provider: .cursor, accountKind: .oauth, displayName: "Cursor",
                isActive: true, quotaUnavailable: unavailable, primaryWindows: [low, exhausted]
            )
        }

        let failed = account(unavailable: true)
        #expect(failed.bottleneckRemainingFraction == nil)
        #expect(bar(exhausted, in: failed).fillColor == .blue)
        #expect(symbol(exhausted, in: failed) == "exclamationmark.circle.fill")
        #expect(symbol(exhausted, in: failed, differentiate: false) == nil)

        let live = account(unavailable: false)
        #expect(bar(low, in: live).fillColor == .orange)
        #expect(symbol(low, in: live) == "exclamationmark.triangle.fill")
        #expect(bar(exhausted, in: live).fillColor == .red)
        #expect(symbol(exhausted, in: live) == "exclamationmark.octagon.fill")
        #expect(symbol(exhausted, in: live, differentiate: false) == nil)
    }
}
