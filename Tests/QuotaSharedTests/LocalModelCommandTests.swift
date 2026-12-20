import Foundation
import Testing
@testable import QuotaShared

@Suite("Local model control transport")
struct LocalModelCommandTests {
    private let now = Date(timeIntervalSinceReferenceDate: 750_000_000)
    private let revision = UUID()
    private var start: LocalModelCommand { LocalModelCommand(revision: revision, enabled: true, now: now) }

    @Test("Commands carry just a requested state, nonce, session revision and timestamp")
    func wireFormat() throws {
        let command = start
        let data = try command.encoded()
        #expect(try LocalModelCommand.decode(data) == command)
        var fields = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(fields.keys) == ["id", "revision", "enabled", "issuedAt"])
        fields["arguments"] = ["unexpected"]
        #expect(throws: CompanionSnapshotError.self) {
            try LocalModelCommand.decode(JSONSerialization.data(withJSONObject: fields))
        }
        fields["arguments"] = nil
        for invalid in [1, "true", NSNull()] as [Any] {
            fields["enabled"] = invalid
            #expect(throws: CompanionSnapshotError.self) {
                try LocalModelCommand.decode(JSONSerialization.data(withJSONObject: fields))
            }
        }
        for badData in [Data(), Data(repeating: 32, count: LocalModelCommand.maximumBytes + 1)] {
            #expect(throws: CompanionSnapshotError.self) { try LocalModelCommand.decode(badData) }
        }
    }

    @Test("A short window, one Mac, permission and an unconsumed revision are all required")
    func eligibility() {
        let command = start
        let off = LocalModelSummary(state: .off, revision: revision, remoteControlEnabled: true)
        for seconds in [-5, 0, 59] {
            #expect(command.matches(off, at: now.addingTimeInterval(Double(seconds))))
        }
        for seconds in [-6, 60, 500] {
            #expect(!command.matches(off, at: now.addingTimeInterval(Double(seconds))))
        }
        let denied: [LocalModelSummary?] = [
            nil, .init(state: .off, revision: UUID(), remoteControlEnabled: true),
            .init(state: .off, revision: revision, remoteControlEnabled: false),
            .init(state: .starting, revision: revision, remoteControlEnabled: true),
            .init(state: .unavailable, revision: revision, remoteControlEnabled: true),
            .init(state: .off, revision: revision, remoteControlEnabled: true, acknowledgedID: command.id, result: .busy)
        ]
        for state in denied { #expect(!command.matches(state, at: now)) }
        let record = "mac-" + UUID().uuidString
        #expect(CompanionCloudSchema.acceptsMacRecordName(record))
        for badName in ["", "mac-invalid", String(record.dropFirst(4)), record + "/command"] {
            #expect(!CompanionCloudSchema.acceptsMacRecordName(badName))
        }
        #expect(CompanionCloudSchema.controlZoneName != CompanionCloudSchema.zoneName)
    }

    @Test("Phone retains four periods, watch retains only today, and older snapshots omit local capabilities")
    func projection() throws {
        let today = LocalModelMetrics(requests: 2, inputTokens: 4, outputTokens: 8, cacheReadTokens: 3)
        let all = today.adding(today)
        let model = LocalModelSummary(
            state: .idle, revision: revision, remoteControlEnabled: true,
            acknowledgedID: UUID(), result: .accepted,
            usage: [.today: today, .sevenDays: today, .thirtyDays: all, .all: all]
        )
        let snapshot = CompanionSnapshot.demo(now: now, localModel: model)
        let phone = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(snapshot))
        #expect(phone.localModel == model)
        let context = try WatchSummary.context(snapshot: phone, isExample: false)
        let watch = try #require(WatchSummary.read(context)?.localModel)
        #expect(watch.revision == revision)
        #expect(watch.acknowledgedID == model.acknowledgedID)
        #expect(watch.today == today)
        #expect(watch.usage(for: .all) == nil)
        #expect(watch.usage(for: .sevenDays) == nil)
        #expect(watch.usage(for: .thirtyDays) == nil)
        let old = CompanionSnapshot.demo(now: now)
        #expect(try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(old)).localModel == nil)
        #expect(try WatchSummary.read(WatchSummary.context(snapshot: old, isExample: false))?.localModel == nil)
    }

    @Test("Malformed usage and mismatched acknowledgements are rejected")
    func invalidSnapshot() throws {
        let valid = LocalModelMetrics(requests: 1, inputTokens: 10, outputTokens: 5)
        let data = try JSONEncoder().encode(valid)
        var fields = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields["inputTokens"] = -1
        let invalid = try JSONDecoder().decode(LocalModelMetrics.self, from: JSONSerialization.data(withJSONObject: fields))
        for model in [
            LocalModelSummary(state: .off, revision: revision, remoteControlEnabled: false, usage: [.all: invalid]),
            LocalModelSummary(state: .idle, revision: revision, remoteControlEnabled: true, result: .accepted)
        ] {
            #expect(throws: CompanionSnapshotError.self) {
                try CompanionSnapshotCodec.encode(.demo(now: now, localModel: model))
            }
        }
    }
}
