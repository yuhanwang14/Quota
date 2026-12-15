import Foundation
import Testing
@testable import QuotaShared

@Suite("Companion snapshot contract")
struct CompanionSnapshotTests {
    @Test("Demo snapshot round-trips through the codec")
    func demoRoundTrip() throws {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let snapshot = CompanionSnapshot.demo(now: now)
        let data = try CompanionSnapshotCodec.encode(snapshot)
        #expect(data.count < 64 * 1024)
        let decoded = try CompanionSnapshotCodec.decode(data)
        #expect(decoded.groups == snapshot.groups)
        #expect(decoded.usage.count == 4)
        #expect(decoded.rings.count == 3)
        let claude = try #require(decoded.rings.first { $0.family == .claude })
        let gpt = try #require(decoded.rings.first { $0.family == .gpt })
        let gemini = try #require(decoded.rings.first { $0.family == .gemini })
        #expect(claude.dualLayerRemaining != nil)
        #expect(gpt.dualLayerRemaining != nil)
        #expect(gemini.dualLayerRemaining == nil)
    }

    @Test("Legacy ring payloads without dual-layer fields decode and single-layer snapshots round-trip")
    func legacyRingJSONDecodesAndSingleLayerRoundTrips() throws {
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-15T00:00:00Z",
          "timeZoneIdentifier": "UTC",
          "rings": [
            {"family": "claude", "remainingFraction": 0.62, "alertLevel": 0},
            {"family": "gpt", "remainingFraction": 0.41, "alertLevel": 0},
            {"family": "gemini", "remainingFraction": 0.18, "alertLevel": 1}
          ],
          "overallAlertLevel": 1,
          "groups": [],
          "usage": []
        }
        """
        let compressedLegacy = try (Data(legacyJSON.utf8) as NSData).compressed(using: .lzfse) as Data
        let decodedLegacy = try CompanionSnapshotCodec.decode(compressedLegacy)
        #expect(decodedLegacy.rings.count == 3)
        #expect(decodedLegacy.rings.allSatisfy { $0.fiveHourRemaining == nil && $0.weeklyRemaining == nil })

        let reencoded = try CompanionSnapshotCodec.encode(decodedLegacy)
        let roundTripped = try CompanionSnapshotCodec.decode(reencoded)
        #expect(roundTripped == decodedLegacy)
    }

    @Test("Dual-layer ring fields outside 0...1 or non-finite are rejected on encode and decode")
    func rejectsInvalidDualLayerRingFractions() throws {
        let base = CompanionSnapshot.demo()
        let invalidRingValues: [(fiveHour: Double?, weekly: Double?, field: String)] = [
            (-0.01, 0.5, "ring.fiveHourRemaining"),
            (1.01, 0.5, "ring.fiveHourRemaining"),
            (.nan, 0.5, "ring.fiveHourRemaining"),
            (.infinity, 0.5, "ring.fiveHourRemaining"),
            (0.5, -0.2, "ring.weeklyRemaining"),
            (0.5, 1.5, "ring.weeklyRemaining"),
            (0.5, .nan, "ring.weeklyRemaining")
        ]
        for entry in invalidRingValues {
            let snapshot = CompanionSnapshot(
                generatedAt: base.generatedAt,
                timeZoneIdentifier: base.timeZoneIdentifier,
                quotaUpdatedAt: nil,
                usageUpdatedAt: nil,
                rings: [
                    CompanionRing(
                        family: .claude,
                        remainingFraction: 0.5,
                        alertLevel: .none,
                        fiveHourRemaining: entry.fiveHour,
                        weeklyRemaining: entry.weekly
                    )
                ],
                overallAlertLevel: .none,
                groups: [],
                usage: []
            )
            #expect(throws: CompanionSnapshotError.invalidContent(field: entry.field)) {
                try CompanionSnapshotCodec.encode(snapshot)
            }
        }

        let outOfRangeJSON = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-15T00:00:00Z",
          "timeZoneIdentifier": "UTC",
          "rings": [
            {"family": "claude", "remainingFraction": 0.5, "alertLevel": 0, "fiveHourRemaining": 1.2, "weeklyRemaining": 0.5}
          ],
          "overallAlertLevel": 0,
          "groups": [],
          "usage": []
        }
        """
        let compressedInvalid = try (Data(outOfRangeJSON.utf8) as NSData).compressed(using: .lzfse) as Data
        #expect(throws: CompanionSnapshotError.invalidContent(field: "ring.fiveHourRemaining")) {
            try CompanionSnapshotCodec.decode(compressedInvalid)
        }
    }

    @Test("Text that looks like an email, path or key is rejected")
    func rejectsSensitiveText() throws {
        let base = CompanionSnapshot.demo()
        for bad in ["alice@example.com", "/Users/alice", "sk-live-123", "a****b", "file:///tmp"] {
            let account = CompanionAccount(id: "x", name: bad, poolLabel: nil, slotTag: nil, planTitle: nil, planLevel: nil, isStarred: false, status: .normal, windows: [])
            let snapshot = CompanionSnapshot(
                generatedAt: base.generatedAt,
                timeZoneIdentifier: base.timeZoneIdentifier,
                quotaUpdatedAt: nil,
                usageUpdatedAt: nil,
                rings: [],
                overallAlertLevel: .none,
                groups: [CompanionAccountGroup(group: .other, accounts: [account])],
                usage: []
            )
            #expect(throws: CompanionSnapshotError.invalidContent(field: "account.name")) {
                try CompanionSnapshotCodec.encode(snapshot)
            }
        }
    }

    @Test("A newer schema version is reported instead of decoded")
    func rejectsNewerSchema() throws {
        let base = CompanionSnapshot.demo()
        let newer = CompanionSnapshot(
            schemaVersion: CompanionSnapshot.currentSchemaVersion + 1,
            generatedAt: base.generatedAt,
            timeZoneIdentifier: base.timeZoneIdentifier,
            quotaUpdatedAt: nil,
            usageUpdatedAt: nil,
            rings: [],
            overallAlertLevel: .none,
            groups: [],
            usage: []
        )
        let data = try CompanionSnapshotCodec.encode(newer)
        #expect(throws: CompanionSnapshotError.unsupportedSchema(version: CompanionSnapshot.currentSchemaVersion + 1)) {
            try CompanionSnapshotCodec.decode(data)
        }
    }

    @Test("Garbage payloads are unreadable")
    func rejectsGarbage() {
        #expect(throws: CompanionSnapshotError.unreadablePayload) {
            try CompanionSnapshotCodec.decode(Data("not a snapshot".utf8))
        }
    }

    @Test("Quota and usage freshness use their own timestamps independently of generatedAt")
    func independentQuotaAndUsageFreshness() {
        let now = Date(timeIntervalSince1970: 1_797_076_800)
        let staleQuotaSnapshot = CompanionSnapshot(
            generatedAt: now.addingTimeInterval(-60),
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: now.addingTimeInterval(-35 * 60),
            usageUpdatedAt: now.addingTimeInterval(-10 * 60),
            rings: [],
            overallAlertLevel: .none,
            groups: [],
            usage: []
        )
        #expect(staleQuotaSnapshot.isQuotaStale(now: now))
        #expect(!staleQuotaSnapshot.isUsageStale(now: now))
        #expect(staleQuotaSnapshot.quotaStaleAt == now.addingTimeInterval(-5 * 60))
        #expect(staleQuotaSnapshot.usageStaleAt == now.addingTimeInterval(20 * 60))
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        #expect(staleQuotaSnapshot.quotaFreshnessText(now: now, locale: zh) == "更新于 35 分钟前")
        #expect(staleQuotaSnapshot.usageFreshnessText(now: now, locale: zh) == "更新于 10 分钟前")
        #expect(staleQuotaSnapshot.quotaFreshnessText(now: now, locale: en) == "Updated 35m ago")
        #expect(staleQuotaSnapshot.usageFreshnessText(now: now, locale: en) == "Updated 10m ago")

        let staleUsageSnapshot = CompanionSnapshot(
            generatedAt: now.addingTimeInterval(-60),
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: now.addingTimeInterval(-5 * 60),
            usageUpdatedAt: now.addingTimeInterval(-35 * 60),
            rings: [],
            overallAlertLevel: .none,
            groups: [],
            usage: []
        )
        #expect(!staleUsageSnapshot.isQuotaStale(now: now))
        #expect(staleUsageSnapshot.isUsageStale(now: now))
        #expect(staleUsageSnapshot.quotaFreshnessText(now: now, locale: zh) == "更新于 5 分钟前")
        #expect(staleUsageSnapshot.usageFreshnessText(now: now, locale: zh) == "更新于 35 分钟前")
        #expect(staleUsageSnapshot.quotaFreshnessText(now: now, locale: en) == "Updated 5m ago")
        #expect(staleUsageSnapshot.usageFreshnessText(now: now, locale: en) == "Updated 35m ago")

        let legacySnapshot = CompanionSnapshot(
            generatedAt: now.addingTimeInterval(-31 * 60),
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: nil,
            usageUpdatedAt: nil,
            rings: [],
            overallAlertLevel: .none,
            groups: [],
            usage: []
        )
        #expect(legacySnapshot.isQuotaStale(now: now))
        #expect(legacySnapshot.isUsageStale(now: now))
        #expect(!legacySnapshot.isQuotaStale(now: now.addingTimeInterval(-120)))
        #expect(!legacySnapshot.isUsageStale(now: now.addingTimeInterval(-120)))
    }

    @Test("Window kind, slotKind and poolKind decode backward-compatibly, round-trip, and localize legacy Chinese tags")
    func windowAndAccountKindLocalizationAndCompatibility() throws {
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-15T00:00:00Z",
          "timeZoneIdentifier": "UTC",
          "rings": [],
          "overallAlertLevel": 0,
          "groups": [
            {
              "group": "codex",
              "accounts": [
                {
                  "id": "a1",
                  "name": "z***1",
                  "poolLabel": null,
                  "slotTag": "原生",
                  "isStarred": true,
                  "status": "normal",
                  "windows": [
                    { "label": "5h", "remainingFraction": 0.8, "isDisabled": false, "alertLevel": 0 },
                    { "label": "周", "remainingFraction": 0.6, "isDisabled": false, "alertLevel": 0 },
                    { "label": "月", "remainingFraction": 0.7, "isDisabled": false, "alertLevel": 0 },
                    { "label": "日", "remainingFraction": 0.9, "isDisabled": false, "alertLevel": 0 },
                    { "label": "CustomWindow", "remainingFraction": 0.5, "isDisabled": false, "alertLevel": 0 }
                  ]
                },
                {
                  "id": "a2",
                  "name": "k***7",
                  "poolLabel": "Claude 与 GPT",
                  "slotTag": "池",
                  "isStarred": false,
                  "status": "normal",
                  "windows": []
                },
                {
                  "id": "a3",
                  "name": "c***9",
                  "poolLabel": "Pro · abcd",
                  "slotTag": "槽2",
                  "isStarred": false,
                  "status": "normal",
                  "windows": []
                }
              ]
            }
          ],
          "usage": []
        }
        """
        let compressed = try (Data(legacyJSON.utf8) as NSData).compressed(using: .lzfse) as Data
        let decoded = try CompanionSnapshotCodec.decode(compressed)
        let accounts = try #require(decoded.groups.first?.accounts)
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        #expect(accounts[0].slotKind == nil)
        #expect(accounts[0].poolKind == nil)
        #expect(accounts[0].windows.allSatisfy { $0.kind == nil })
        #expect(accounts[0].localizedSlotTag(locale: en) == "Native")
        #expect(accounts[0].localizedSlotTag(locale: zh) == "原生")
        #expect(accounts[0].windows.map { $0.localizedLabel(locale: en) } == ["5h", "Week", "Month", "Day", "CustomWindow"])
        #expect(accounts[0].windows.map { $0.localizedLabel(locale: zh) } == ["5h", "周", "月", "日", "CustomWindow"])

        #expect(accounts[1].localizedSlotTag(locale: en) == "Pool")
        #expect(accounts[1].localizedSlotTag(locale: zh) == "池")
        #expect(accounts[1].localizedPoolLabel(locale: en) == "Claude & GPT")
        #expect(accounts[1].localizedPoolLabel(locale: zh) == "Claude 与 GPT")

        #expect(accounts[2].localizedSlotTag(locale: en) == "Slot 2")
        #expect(accounts[2].localizedSlotTag(locale: zh) == "槽2")
        #expect(accounts[2].localizedPoolLabel(locale: en) == "Pro · abcd")
        #expect(accounts[2].localizedPoolLabel(locale: zh) == "Pro · abcd")

        let structured = CompanionSnapshot(
            generatedAt: decoded.generatedAt,
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: nil,
            usageUpdatedAt: nil,
            rings: [],
            overallAlertLevel: .none,
            groups: [
                CompanionAccountGroup(group: .antigravity, accounts: [
                    CompanionAccount(
                        id: "b1",
                        name: "q***z",
                        poolLabel: "ignored-legacy",
                        poolKind: .claudeAndGPT,
                        slotTag: "ignored-slot",
                        slotKind: .slot(3),
                        planTitle: "Ultra",
                        planLevel: .top,
                        isStarred: true,
                        status: .normal,
                        windows: [
                            CompanionWindow(label: "周", kind: .weekly, remainingFraction: 0.4, resetsAt: nil, isDisabled: false, alertLevel: .none),
                            CompanionWindow(label: "MyModel", kind: .other, remainingFraction: 0.9, resetsAt: nil, isDisabled: false, alertLevel: .none)
                        ]
                    )
                ])
            ],
            usage: []
        )
        let encoded = try CompanionSnapshotCodec.encode(structured)
        let roundTripped = try CompanionSnapshotCodec.decode(encoded)
        let rtAccount = try #require(roundTripped.groups.first?.accounts.first)
        #expect(rtAccount.slotKind == .slot(3))
        #expect(rtAccount.poolKind == .claudeAndGPT)
        #expect(rtAccount.windows.map(\.kind) == [.weekly, .other])
        #expect(rtAccount.localizedSlotTag(locale: en) == "Slot 3")
        #expect(rtAccount.localizedSlotTag(locale: zh) == "槽3")
        #expect(rtAccount.localizedPoolLabel(locale: en) == "Claude & GPT")
        #expect(rtAccount.localizedPoolLabel(locale: zh) == "Claude 与 GPT")
        #expect(rtAccount.windows.map { $0.localizedLabel(locale: en) } == ["Week", "MyModel"])
        #expect(rtAccount.windows.map { $0.localizedLabel(locale: zh) } == ["周", "MyModel"])

        let demo = CompanionSnapshot.demo()
        let demoAccounts = demo.groups.flatMap(\.accounts)
        #expect(demoAccounts.allSatisfy { $0.slotKind != nil || $0.poolKind != nil })
        #expect(demoAccounts.flatMap(\.windows).allSatisfy { $0.kind == .fiveHour || $0.kind == .weekly })

        #expect(CompanionPoolKind.matchingLegacyLabel("Claude & GPT") == .claudeAndGPT)
        #expect(CompanionPoolKind.matchingLegacyLabel("Claude 与 GPT") == .claudeAndGPT)
        #expect(CompanionPoolKind.matchingLegacyLabel("Claude and GPT models") == .claudeAndGPT)
        #expect(CompanionPoolKind.matchingLegacyLabel("Gemini") == .gemini)
        #expect(CompanionPoolKind.matchingLegacyLabel("Gemini Models") == .gemini)
        #expect(CompanionAccount.localizedPoolLabel(poolKind: nil, legacyLabel: "Claude & GPT", locale: zh) == "Claude 与 GPT")
        #expect(CompanionAccount.localizedPoolLabel(poolKind: nil, legacyLabel: "Claude and GPT models", locale: zh) == "Claude 与 GPT")
        #expect(CompanionAccount.localizedPoolLabel(poolKind: nil, legacyLabel: "Claude 与 GPT", locale: en) == "Claude & GPT")
    }
}
