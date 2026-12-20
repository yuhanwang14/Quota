import Foundation
import QuotaCore
import Testing

@Suite("Native Gemini ring")
struct NativeGeminiRingTests {
    @Test("Starred ocx gateways retain their service reading without supplying Gemini quota",
          arguments: ["antigravity", "google-antigravity"], [false, true])
    func gatewayAndNativePool(provider: String, includeNative: Bool) throws {
        let json = """
        {"accounts":[{"provider":"\(provider)","id":"gateway","active":true,"quota":{"weeklyPercent":100}}]}
        """
        let gateway = try #require(try OcxQuotaMapper.map(jsonData: Data(json.utf8)).first)
        let native = QuotaAccount(
            id: "agy:fixture", source: .agy, provider: .antigravity, accountKind: .modelGroup,
            displayName: "Native", poolKind: .gemini, isActive: true,
            primaryWindows: [QuotaWindow(id: "week", label: "Week", kind: .weekly, metric: .utilization(usedFraction: 0.2))]
        )
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshot = CoordinatorSnapshot(
            ocxAccounts: .init(value: [gateway], fetchedAt: now),
            agyAccounts: .init(value: includeNative ? [native] : [], fetchedAt: now)
        )
        let pins = Set(snapshot.allQuotaAccounts.map(\.id))
        let preferences = UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: pins)
        let readings = FocusAggregator.capacityWeightedReadingsByGroup(
            accounts: snapshot.allQuotaAccounts, focusedIDs: pins, capacityMultiplier: { _ in 1 }
        )
        let expected: Double? = includeNative ? 0.8 : nil
        #expect(readings[.antigravity]?.weekly == expected)
        #expect(gateway.id == "ocx:\(provider):gateway")
        #expect(gateway.quotaProvider.visualGroup == .other)
        #expect(gateway.quotaProvider.quotaService?.id == "google-antigravity")

        let projected = CompanionSnapshotProjector.project(
            snapshot: snapshot, preferences: preferences, usageReports: [:], now: now, timeZone: .gmt
        )
        #expect(projected.rings.first { $0.family == .gemini }?.remainingFraction == expected)
        let services = try #require(projected.groups.first { $0.group == .other })
        let card = try #require(services.accounts.first { $0.quotaService?.id == "google-antigravity" })
        #expect(card.isStarred)
        #expect(card.windows.first?.remainingFraction == 0)
        #expect(card.windows.first?.alertLevel == .red)
    }
}
