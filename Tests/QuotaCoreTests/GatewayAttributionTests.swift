import Foundation
import QuotaShared
import Testing
@testable import QuotaCore

@Suite("Service quota and model usage")
struct GatewayAttributionTests {
    private let now = Date(timeIntervalSince1970: 1_704_110_400)

    @Test("Mixed gateways bill their own accounts while the timeline and phone follow the models")
    func independentServicesAndUsage() throws {
        let accountJSON = """
        {"accounts":[
          {"provider":"cursor","id":"cur","active":true,"quota":{"monthlyPercent":35,"customWindows":[
            {"label":"First-party models","percent":13},{"label":"API usage","percent":57}]}},
          {"provider":"opencode-go","id":"go","active":true,"type":"api-key",
           "quota":{"fiveHourPercent":33,"weeklyPercent":46,"monthlyPercent":62}},
          {"provider":"google","id":"g","type":"api-key","plan":"Pro"},
          {"provider":"opencode-zen","id":"zen","active":true,"type":"api-key"},
          {"provider":"deepseek","id":"ds","type":"api-key",
           "quota":{"customWindows":[{"label":"API balance (¥42.50 total)","percent":0}]}},
          {"provider":"kiro","id":"k","quota":{"monthlyPercent":50,"kiroCreditsUsed":12.5,"kiroCreditsLimit":25}}
        ]}
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(accountJSON.utf8))
        let rows = [
            ("cursor", "claude-opus-5-5"), ("cursor", "gemini-4-neon"),
            ("opencode-go", "deepseek-v4-pro"), ("opencode-go", "claude-opus-5-5"),
            ("google", "gemini-4-neon"), ("opencode-zen", "qwen-plus")
        ].map { service, name in
            """
            {"provider":"\(service)","model":"\(name)","requests":1,"measuredRequests":1,
             "inputTokens":45,"outputTokens":5,"totalTokens":50,"estimatedCostUsd":0.25}
            """
        }.joined(separator: ",")
        let usageJSON = """
        {"summary":{"requests":6,"measuredRequests":6,"inputTokens":270,"outputTokens":30,
          "totalTokens":300,"estimatedCostUsd":1.5},"models":[\(rows)],
          "days":[{"date":"2024-01-01","requests":6,"measuredRequests":6,"totalTokens":300,"models":[\(rows)]}]}
        """
        let usage = try OcxUsageMapper.map(jsonData: Data(usageJSON.utf8), expectedRange: .all, timeZone: .gmt)
        let state = CoordinatorSnapshot(
            ocxAccounts: .init(value: accounts, fetchedAt: now),
            ocxUsageAll: .init(value: usage, fetchedAt: now)
        )
        let preferences = UserPreferences()
        let reports = CompanionSnapshotProjector.overviewReports(for: state, preferences: preferences, now: now, timeZone: .gmt)
        let report = try #require(reports[.all])
        let expected: [ModelFamily: Int64] = [.claude: 100, .gemini: 100, .deepseek: 50, .qwen: 50]
        #expect(report.models.count == 4)
        #expect(report.summary.totalTokens == 300)
        #expect(report.summary.estimatedCostUsd == 1.5)
        for (family, total) in expected {
            #expect(report.days.first?.tokensByFamily[family] == total)
            #expect(report.models.first { $0.family == family }?.totalTokens == total)
        }
        let projected = CompanionSnapshotProjector.project(
            snapshot: state, preferences: preferences, usageReports: reports, now: now, timeZone: .gmt
        )
        let phone = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(projected))
        #expect(phone.rings.isEmpty)
        let phoneFamilies = try #require(phone.usage(for: .all)?.familyUsage)
        #expect(Dictionary(uniqueKeysWithValues: phoneFamilies.map { ($0.family, $0.tokens) }) == expected)
        let visible = phone.groups.flatMap(\.accounts)
        let sections = QuotaService.sections(for: visible, service: \.displayedService)
        #expect(sections.map(\.service.id) == ["cursor", "deepseek", "opencode-go", "kiro"])
        let cursor = try #require(visible.first { $0.quotaService?.id == "cursor" })
        #expect(cursor.providerBrand == nil)
        #expect(cursor.windows.map(\.label) == ["month", "First-party models", "API usage"])
        #expect(cursor.windows.first?.remainingFraction == 0.65)
        let go = try #require(visible.first { $0.quotaService?.id == "opencode-go" })
        #expect(go.windows.map(\.kind) == [.fiveHour, .weekly, .monthly])
        let wallet = try #require(visible.first { $0.quotaService?.id == "deepseek" }?.windows.first)
        #expect(wallet.value == .money("¥42.50"))
        #expect(wallet.remainingFraction == nil)
        let credits = visible.first { $0.quotaService?.id == "kiro" }?.windows.last
        #expect(credits?.value == .credits(12.5))
        #expect(credits?.remainingFraction == nil)
    }

    @Test("An empty provider list cannot consume the phone's account budget")
    func visibilityBeforeBudget() throws {
        let empty = (0...CompanionSnapshotCodec.maximumAccounts).map { index in
            #"{"provider":"google","id":"key\#(index)","type":"api-key"}"#
        }.joined(separator: ",")
        let json = """
        {"accounts":[\(empty),{"provider":"opencode-go","id":"last","quota":{"weeklyPercent":100}}]}
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(json.utf8))
        let state = CoordinatorSnapshot(ocxAccounts: .init(value: accounts, fetchedAt: now))
        let payload = CompanionSnapshotProjector.project(
            snapshot: state, preferences: UserPreferences(), usageReports: [:], now: now, timeZone: .gmt
        )
        #expect(payload.groups.flatMap(\.accounts).compactMap(\.quotaService?.id) == ["opencode-go"])
        #expect(payload.groups.first?.accounts.first?.windows.first?.remainingFraction == 0)
    }
    @Test("Unknown custom provider names and stale percentages stay out of the live readings")
    func unknownAndStale() throws {
        let input = """
        {"accounts":[
          {"provider":"private-customer-tag","id":"never-show-me","type":"api-key","quota":{"weeklyPercent":40}},
          {"provider":"openai","id":"main","active":true,"quotaUnknownReason":"read_failed","quota":{"weeklyPercent":10}},
          {"provider":"cursor","id":"cur","active":true,"quotaUnavailable":true,"quota":{"monthlyPercent":30}},
          {"provider":"anthropic","id":"sub","active":true,"quota":{"weeklyPercent":22,
            "displayWindows":[{"label":"Fable","scope":"model","percent":100}]}}
        ]}
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(input.utf8))
        #expect(accounts.filter(\.quotaUnavailable).count == 2)
        let state = CoordinatorSnapshot(ocxAccounts: .init(value: accounts, fetchedAt: now))
        let snapshot = CompanionSnapshotProjector.project(
            snapshot: state, preferences: UserPreferences(), usageReports: [:], now: now, timeZone: .gmt
        )
        let restored = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(snapshot))
        #expect(restored.rings.map(\.family) == [.claude])
        let phone = restored.groups.flatMap(\.accounts)
        #expect(phone.filter { $0.status == .abnormal }.count == 2)
        let inactive = try #require(phone.flatMap(\.windows).first { $0.label == "Fable" })
        #expect(inactive.alertLevel == .none)
        #expect(inactive.isDisplayOnly == true)
        let encoded = String(decoding: try JSONEncoder().encode(restored), as: UTF8.self).lowercased()
        #expect(!encoded.contains("private-customer-tag"))
        #expect(!encoded.contains("never-show-me"))
    }

    @Test("Starring the separate Claude and GPT pool never dilutes the Gemini ring")
    func geminiPoolOnly() throws {
        func pool(_ name: String, kind: CompanionPoolKind, used: Double) -> QuotaAccount {
            QuotaAccount(
                id: "agy:\(name)", source: .agy, provider: .antigravity, accountKind: .modelGroup, displayName: "a***y",
                poolKind: kind, isActive: true, primaryWindows: [
                    QuotaWindow(id: "week", label: "week", kind: .weekly, metric: .utilization(usedFraction: used))
                ]
            )
        }
        let gemini = pool("Gemini Models", kind: .gemini, used: 0.2)
        let shared = pool("Claude and GPT", kind: .claudeAndGPT, used: 0.8)
        let state = CoordinatorSnapshot(agyAccounts: .init(value: [gemini, shared], fetchedAt: now))
        let preferences = UserPreferences(hasCustomizedPins: true, pinnedAccountIDs: [gemini.id, shared.id])
        let phone = CompanionSnapshotProjector.project(
            snapshot: state, preferences: preferences, usageReports: [:], now: now, timeZone: .gmt
        )
        #expect(phone.rings.first { $0.family == .gemini }?.remainingFraction == 0.8)
        #expect(phone.groups.flatMap(\.accounts).filter(\.isStarred).count == 2)
    }

    @Test("Thresholds are integer percent, zero means off and API account names have a single suffix")
    func thresholdAndName() throws {
        let input = """
        {"accounts":[
          {"provider":"openai","id":"a","autoSwitchThresholdOverride":1},
          {"provider":"anthropic","id":"b","autoSwitchThresholdOverride":0},
          {"provider":"moonshot","id":"c","type":"api-key"}
        ]}
        """
        let accounts = try OcxQuotaMapper.map(jsonData: Data(input.utf8))
        #expect(accounts[0].autoSwitchUsedThreshold == 0.01)
        #expect(accounts[1].autoSwitchUsedThreshold == nil)
        #expect(accounts[2].localizedDisplayName(locale: Locale(identifier: "en")) == "Moonshot API")
    }
}
