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
}
