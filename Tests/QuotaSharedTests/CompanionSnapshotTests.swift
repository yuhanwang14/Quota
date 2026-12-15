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
        #expect(staleQuotaSnapshot.quotaFreshnessText(now: now) == "更新于 35 分钟前")
        #expect(staleQuotaSnapshot.usageFreshnessText(now: now) == "更新于 10 分钟前")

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
        #expect(staleUsageSnapshot.quotaFreshnessText(now: now) == "更新于 5 分钟前")
        #expect(staleUsageSnapshot.usageFreshnessText(now: now) == "更新于 35 分钟前")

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
}
