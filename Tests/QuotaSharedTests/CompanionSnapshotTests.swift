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

    @Test("Widget freshness text is nil when fresh and returns relative age when stale")
    func widgetFreshnessTextMatchesStaleness() {
        let now = Date(timeIntervalSince1970: 1_797_076_800)
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        let fresh = CompanionSnapshot(
            generatedAt: now.addingTimeInterval(-3 * 60),
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: now.addingTimeInterval(-3 * 60),
            usageUpdatedAt: now.addingTimeInterval(-29 * 60),
            rings: [],
            overallAlertLevel: .none,
            groups: [],
            usage: []
        )
        #expect(!fresh.isQuotaStale(now: now))
        #expect(!fresh.isUsageStale(now: now))
        #expect(fresh.quotaWidgetFreshnessText(now: now, locale: en) == nil)
        #expect(fresh.quotaWidgetFreshnessText(now: now, locale: zh) == nil)
        #expect(fresh.usageWidgetFreshnessText(now: now, locale: en) == nil)
        #expect(fresh.usageWidgetFreshnessText(now: now, locale: zh) == nil)

        let stale = CompanionSnapshot(
            generatedAt: now,
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: now.addingTimeInterval(-35 * 60),
            usageUpdatedAt: now.addingTimeInterval(-45 * 60),
            rings: [],
            overallAlertLevel: .none,
            groups: [],
            usage: []
        )
        #expect(stale.isQuotaStale(now: now))
        #expect(stale.isUsageStale(now: now))
        #expect(stale.quotaWidgetFreshnessText(now: now, locale: en) == "35m ago")
        #expect(stale.quotaWidgetFreshnessText(now: now, locale: zh) == "35 分钟前")
        #expect(stale.usageWidgetFreshnessText(now: now, locale: en) == "45m ago")
        #expect(stale.usageWidgetFreshnessText(now: now, locale: zh) == "45 分钟前")

        let boundary = CompanionSnapshot(
            generatedAt: now,
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: now.addingTimeInterval(-CompanionSnapshot.staleAge),
            usageUpdatedAt: now.addingTimeInterval(-CompanionSnapshot.staleAge + 1),
            rings: [],
            overallAlertLevel: .none,
            groups: [],
            usage: []
        )
        #expect(boundary.quotaWidgetFreshnessText(now: now, locale: en) == "30m ago")
        #expect(boundary.usageWidgetFreshnessText(now: now, locale: en) == nil)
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

    @Test("Round 4 M2/M3: Generated fallback windows, daily windows, legacy other labels and unclassified names localize without leakage")
    func generatedWindowsAndUnclassifiedLocalization() throws {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        let legacyOtherJSON = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-04-06T12:00:00Z",
          "timeZoneIdentifier": "UTC",
          "rings": [],
          "overallAlertLevel": 0,
          "groups": [
            {
              "group": "other",
              "accounts": [
                {
                  "id": "u1",
                  "name": "未归类 API · ab12cd",
                  "poolLabel": null,
                  "slotTag": null,
                  "planTitle": null,
                  "planLevel": null,
                  "isStarred": false,
                  "status": "normal",
                  "windows": [
                    { "label": "日", "kind": "other", "remainingFraction": 0.8, "resetsAt": null, "isDisabled": false, "alertLevel": 0 },
                    { "label": "自定义 1", "kind": "other", "remainingFraction": 0.7, "resetsAt": null, "isDisabled": false, "alertLevel": 0 },
                    { "label": "子窗口 2", "kind": "other", "remainingFraction": 0.6, "resetsAt": null, "isDisabled": false, "alertLevel": 0 },
                    { "label": "窗口 3", "kind": "other", "remainingFraction": 0.5, "resetsAt": null, "isDisabled": false, "alertLevel": 0 },
                    { "label": "CustomUserPool", "kind": "other", "remainingFraction": 0.4, "resetsAt": null, "isDisabled": false, "alertLevel": 0 }
                  ]
                },
                {
                  "id": "u2",
                  "name": "未归类",
                  "isUnclassifiedName": true,
                  "poolLabel": null,
                  "slotTag": null,
                  "planTitle": null,
                  "planLevel": null,
                  "isStarred": false,
                  "status": "normal",
                  "windows": []
                },
                {
                  "id": "u3",
                  "name": "Unclassified",
                  "isUnclassifiedName": false,
                  "poolLabel": null,
                  "slotTag": null,
                  "planTitle": null,
                  "planLevel": null,
                  "isStarred": false,
                  "status": "normal",
                  "windows": []
                }
              ]
            }
          ],
          "usage": [
            {
              "range": "today",
              "requests": 1,
              "totalTokens": 100,
              "inputTokens": 50,
              "outputTokens": 50,
              "cacheReadTokens": 0,
              "unpricedTokens": 0,
              "daily": [],
              "models": [
                { "displayName": "未归类", "family": "other", "requests": 1, "totalTokens": 100 }
              ]
            }
          ]
        }
        """
        let compressed = try (Data(legacyOtherJSON.utf8) as NSData).compressed(using: .lzfse) as Data
        let decoded = try CompanionSnapshotCodec.decode(compressed)
        let accounts = try #require(decoded.groups.first?.accounts)

        #expect(accounts[0].localizedName(locale: en) == "Unclassified API · ab12cd")
        #expect(accounts[0].localizedName(locale: zh) == "未归类 API · ab12cd")
        #expect(accounts[0].windows.map { $0.localizedLabel(locale: en) } == ["Day", "Custom 1", "Sub-window 2", "Window 3", "CustomUserPool"])
        #expect(accounts[0].windows.map { $0.localizedLabel(locale: zh) } == ["日", "自定义 1", "子窗口 2", "窗口 3", "CustomUserPool"])

        #expect(accounts[1].localizedName(locale: en) == "Unclassified")
        #expect(accounts[1].localizedName(locale: zh) == "未归类")
        #expect(accounts[2].localizedName(locale: en) == "Unclassified")
        #expect(accounts[2].localizedName(locale: zh) == "Unclassified")

        let legacyModel = try #require(decoded.usage.first?.models.first)
        #expect(legacyModel.localizedDisplayName(locale: en) == "Unclassified")
        #expect(legacyModel.localizedDisplayName(locale: zh) == "未归类")

        let generated = CompanionSnapshot(
            generatedAt: decoded.generatedAt,
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: nil,
            usageUpdatedAt: nil,
            rings: [],
            overallAlertLevel: .none,
            groups: [
                CompanionAccountGroup(group: .other, accounts: [
                    CompanionAccount(
                        id: "g1",
                        name: "未归类 · zz11",
                        isUnclassifiedName: true,
                        poolLabel: nil,
                        slotTag: nil,
                        planTitle: nil,
                        planLevel: nil,
                        isStarred: false,
                        status: .normal,
                        windows: [
                            CompanionWindow(label: "自定义 1", kind: .other, generatedKind: .custom, generatedIndex: 1, remainingFraction: 0.7, resetsAt: nil, isDisabled: false, alertLevel: .none),
                            CompanionWindow(label: "子窗口 2", kind: .other, generatedKind: .subwindow, generatedIndex: 2, remainingFraction: 0.6, resetsAt: nil, isDisabled: false, alertLevel: .none),
                            CompanionWindow(label: "窗口 3", kind: .other, generatedKind: .window, generatedIndex: 3, remainingFraction: 0.5, resetsAt: nil, isDisabled: false, alertLevel: .none),
                            CompanionWindow(label: "日", kind: .daily, remainingFraction: 0.4, resetsAt: nil, isDisabled: false, alertLevel: .none)
                        ]
                    )
                ])
            ],
            usage: [
                CompanionUsageSummary(
                    range: .today,
                    requests: 2,
                    totalTokens: 200,
                    inputTokens: 100,
                    outputTokens: 100,
                    cacheReadTokens: 0,
                    cacheHitRate: nil,
                    estimatedCostUsd: nil,
                    unpricedTokens: 0,
                    daily: [],
                    models: [
                        CompanionModelRow(displayName: "未归类", isUnclassified: true, family: .other, requests: 1, totalTokens: 100, estimatedCostUsd: nil),
                        CompanionModelRow(displayName: "Unclassified", isUnclassified: false, family: .other, requests: 1, totalTokens: 100, estimatedCostUsd: nil)
                    ]
                )
            ]
        )
        let rt = try CompanionSnapshotCodec.decode(try CompanionSnapshotCodec.encode(generated))
        let rtAccount = try #require(rt.groups.first?.accounts.first)
        #expect(rtAccount.localizedName(locale: en) == "Unclassified · zz11")
        #expect(rtAccount.localizedName(locale: zh) == "未归类 · zz11")
        #expect(rtAccount.windows.map(\.generatedKind) == [.custom, .subwindow, .window, nil])
        #expect(rtAccount.windows.map(\.generatedIndex) == [1, 2, 3, nil])
        #expect(rtAccount.windows.map { $0.localizedLabel(locale: en) } == ["Custom 1", "Sub-window 2", "Window 3", "Day"])
        #expect(rtAccount.windows.map { $0.localizedLabel(locale: zh) } == ["自定义 1", "子窗口 2", "窗口 3", "日"])

        let rtModels = try #require(rt.usage.first?.models)
        #expect(rtModels[0].localizedDisplayName(locale: en) == "Unclassified")
        #expect(rtModels[0].localizedDisplayName(locale: zh) == "未归类")
        #expect(rtModels[1].localizedDisplayName(locale: en) == "Unclassified")
        #expect(rtModels[1].localizedDisplayName(locale: zh) == "Unclassified")
    }

    @Test("Round 5 M3: Unclassified pool disambiguators and widget lowest-window account names localize in en and zh-Hans")
    func unclassifiedPoolLabelsAndWidgetLowestWindowLocalization() throws {
        let en = Locale(identifier: "en")
        let zh = Locale(identifier: "zh-Hans")

        let legacyPoolJSON = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-04-06T12:00:00Z",
          "timeZoneIdentifier": "UTC",
          "rings": [],
          "overallAlertLevel": 0,
          "groups": [
            {
              "group": "other",
              "accounts": [
                {
                  "id": "p1",
                  "name": "未归类",
                  "isUnclassifiedName": true,
                  "poolLabel": "未归类 · ab12",
                  "slotTag": null,
                  "planTitle": null,
                  "planLevel": null,
                  "isStarred": false,
                  "status": "normal",
                  "windows": []
                },
                {
                  "id": "p2",
                  "name": "q***z",
                  "isUnclassifiedName": false,
                  "poolLabel": "Unclassified · cd34",
                  "isUnclassifiedPoolLabel": false,
                  "slotTag": null,
                  "planTitle": null,
                  "planLevel": null,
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
        let decodedLegacy = try CompanionSnapshotCodec.decode(
            try (Data(legacyPoolJSON.utf8) as NSData).compressed(using: .lzfse) as Data
        )
        let legacyAccounts = try #require(decodedLegacy.groups.first?.accounts)
        #expect(legacyAccounts[0].isUnclassifiedPoolLabel == nil)
        #expect(legacyAccounts[0].localizedPoolLabel(locale: en) == "Unclassified · ab12")
        #expect(legacyAccounts[0].localizedPoolLabel(locale: zh) == "未归类 · ab12")
        #expect(legacyAccounts[1].isUnclassifiedPoolLabel == false)
        #expect(legacyAccounts[1].localizedPoolLabel(locale: en) == "Unclassified · cd34")
        #expect(legacyAccounts[1].localizedPoolLabel(locale: zh) == "Unclassified · cd34")

        let now = Date(timeIntervalSince1970: 1_797_076_800)
        let structured = CompanionSnapshot(
            generatedAt: now,
            timeZoneIdentifier: "UTC",
            quotaUpdatedAt: now,
            usageUpdatedAt: nil,
            rings: [],
            overallAlertLevel: .amber,
            groups: [
                CompanionAccountGroup(group: .other, accounts: [
                    CompanionAccount(
                        id: "w1",
                        name: "未归类",
                        isUnclassifiedName: true,
                        poolLabel: "未归类 · zz11",
                        isUnclassifiedPoolLabel: true,
                        slotTag: nil,
                        planTitle: "Pro",
                        planLevel: .entry,
                        isStarred: false,
                        status: .normal,
                        windows: [
                            CompanionWindow(
                                label: "周",
                                kind: .weekly,
                                remainingFraction: 0.12,
                                resetsAt: now.addingTimeInterval(2 * 3600),
                                isDisabled: false,
                                alertLevel: .amber
                            )
                        ]
                    ),
                    CompanionAccount(
                        id: "w2",
                        name: "未归类 API",
                        isUnclassifiedName: true,
                        poolLabel: "未归类 API · yy22",
                        isUnclassifiedPoolLabel: true,
                        slotTag: nil,
                        planTitle: nil,
                        planLevel: nil,
                        isStarred: false,
                        status: .normal,
                        windows: [
                            CompanionWindow(
                                label: "5h",
                                kind: .fiveHour,
                                remainingFraction: 0.45,
                                resetsAt: now.addingTimeInterval(3600),
                                isDisabled: false,
                                alertLevel: .none
                            )
                        ]
                    )
                ])
            ],
            usage: []
        )

        let rt = try CompanionSnapshotCodec.decode(try CompanionSnapshotCodec.encode(structured))
        let rtAccounts = try #require(rt.groups.first?.accounts)
        #expect(rtAccounts[0].isUnclassifiedPoolLabel == true)
        #expect(rtAccounts[0].localizedPoolLabel(locale: en) == "Unclassified · zz11")
        #expect(rtAccounts[0].localizedPoolLabel(locale: zh) == "未归类 · zz11")
        #expect(rtAccounts[1].isUnclassifiedPoolLabel == true)
        #expect(rtAccounts[1].localizedPoolLabel(locale: en) == "Unclassified API · yy22")
        #expect(rtAccounts[1].localizedPoolLabel(locale: zh) == "未归类 API · yy22")

        let lowest = try #require(
            rt.groups
                .flatMap { group in
                    group.accounts.flatMap { account in
                        account.windows.compactMap { window -> (account: CompanionAccount, window: CompanionWindow, remaining: Double)? in
                            guard !window.isDisabled, let remaining = window.remainingFraction else { return nil }
                            return (account, window, remaining)
                        }
                    }
                }
                .min { $0.remaining < $1.remaining }
        )
        #expect(lowest.account.id == "w1")
        #expect(lowest.account.localizedName(locale: en) == "Unclassified")
        #expect(lowest.account.localizedName(locale: zh) == "未归类")
        #expect(lowest.window.localizedLabel(locale: en) == "Week")
        #expect(lowest.window.localizedLabel(locale: zh) == "周")
    }
}
