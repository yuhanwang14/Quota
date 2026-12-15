import Foundation
import Testing
@testable import QuotaCore

@Suite("Companion sync policy")
struct CompanionSyncPolicyTests {
    private let start = Date(timeIntervalSince1970: 1_797_076_800)
    private let signatureA = Data("a".utf8)
    private let signatureB = Data("b".utf8)

    private func makePolicy() -> CompanionSyncPolicy {
        var policy = CompanionSyncPolicy()
        policy.confirmSourceAvailability()
        return policy
    }

    private func publishedPolicy(at date: Date, alertLevel: CompanionAlertLevel = .none) -> CompanionSyncPolicy {
        var policy = makePolicy()
        policy.recordStateChange(alertLevel: alertLevel, at: date)
        policy.recordSuccess(signature: signatureA, alertLevel: alertLevel, builtAt: date, at: date)
        return policy
    }

    @Test("State changes are coalesced into one build 60 seconds after the first change")
    func debounce() {
        var policy = makePolicy()
        #expect(policy.nextBuildDate() == nil)
        policy.recordStateChange(alertLevel: .none, at: start)
        policy.recordStateChange(alertLevel: .none, at: start.addingTimeInterval(30))
        policy.recordStateChange(alertLevel: .none, at: start.addingTimeInterval(50))
        #expect(policy.nextBuildDate() == start.addingTimeInterval(60))
        #expect(!policy.isBuildDue(at: start.addingTimeInterval(59)))
        #expect(policy.isBuildDue(at: start.addingTimeInterval(60)))
    }

    @Test("A heartbeat is due 15 minutes after the last publish without changes")
    func heartbeat() {
        let policy = publishedPolicy(at: start)
        #expect(policy.pendingChangeSince == nil)
        #expect(policy.nextBuildDate() == start.addingTimeInterval(15 * 60))
    }

    @Test("Identical payloads are skipped until the heartbeat is due")
    func identicalPayloadSkip() {
        var policy = publishedPolicy(at: start)
        let later = start.addingTimeInterval(120)
        policy.recordStateChange(alertLevel: .none, at: later)
        #expect(policy.decision(forSignature: signatureA, at: later.addingTimeInterval(60)) == .skipUnchanged)
        #expect(policy.decision(forSignature: signatureB, at: later.addingTimeInterval(60)) == .publish)
        #expect(policy.decision(forSignature: signatureA, at: start.addingTimeInterval(15 * 60)) == .publish)

        policy.recordSkip(builtAt: later.addingTimeInterval(60))
        #expect(policy.pendingChangeSince == nil)
        #expect(policy.lastPublishedAt == start)
        #expect(policy.nextBuildDate() == start.addingTimeInterval(15 * 60))
    }

    @Test("Nothing was published yet, so the first payload is never skipped")
    func firstPayloadPublishes() {
        var policy = makePolicy()
        policy.recordStateChange(alertLevel: .none, at: start)
        #expect(policy.decision(forSignature: signatureA, at: start.addingTimeInterval(60)) == .publish)
    }

    @Test("A rising alert level publishes immediately and a falling one waits for the debounce")
    func alertEscalation() {
        var policy = publishedPolicy(at: start)
        let change = start.addingTimeInterval(200)
        policy.recordStateChange(alertLevel: .amber, at: change)
        #expect(policy.hasAlertEscalation)
        #expect(policy.nextBuildDate() == change)
        policy.recordSuccess(signature: signatureB, alertLevel: .amber, builtAt: change, at: change)

        let calmer = change.addingTimeInterval(100)
        policy.recordStateChange(alertLevel: .none, at: calmer)
        #expect(!policy.hasAlertEscalation)
        #expect(policy.nextBuildDate() == calmer.addingTimeInterval(60))

        policy.recordStateChange(alertLevel: .red, at: calmer.addingTimeInterval(10))
        #expect(policy.nextBuildDate() == calmer)
    }

    @Test("Changes that arrive while a publish is in flight stay pending")
    func changeDuringPublish() {
        var policy = makePolicy()
        policy.recordStateChange(alertLevel: .none, at: start)
        let builtAt = start.addingTimeInterval(60)
        policy.recordStateChange(alertLevel: .none, at: builtAt.addingTimeInterval(1))
        policy.recordSuccess(signature: signatureA, alertLevel: .none, builtAt: builtAt, at: builtAt.addingTimeInterval(2))
        #expect(policy.pendingChangeSince == builtAt.addingTimeInterval(1))
        #expect(policy.nextBuildDate() == builtAt.addingTimeInterval(61))

        var quiet = makePolicy()
        quiet.recordStateChange(alertLevel: .none, at: start)
        quiet.recordSkip(builtAt: builtAt)
        #expect(quiet.pendingChangeSince == nil)
        #expect(quiet.nextBuildDate() == nil)
    }

    @Test("Failures back off exponentially up to 30 minutes")
    func exponentialBackoff() {
        var policy = makePolicy()
        policy.recordStateChange(alertLevel: .none, at: start)
        let attempt = start.addingTimeInterval(60)
        policy.recordFailure(retryAfter: nil, at: attempt)
        #expect(policy.nextBuildDate() == attempt.addingTimeInterval(30))
        policy.recordFailure(retryAfter: nil, at: attempt)
        #expect(policy.nextBuildDate() == attempt.addingTimeInterval(60))
        for _ in 0..<10 {
            policy.recordFailure(retryAfter: nil, at: attempt)
        }
        #expect(policy.nextBuildDate() == attempt.addingTimeInterval(30 * 60))

        policy.recordSuccess(signature: signatureA, alertLevel: .none, builtAt: attempt, at: attempt)
        #expect(policy.consecutiveFailures == 0)
        #expect(policy.retryNotBefore == nil)
    }

    @Test("CloudKit retry-after wins over a shorter backoff and also delays alert escalation")
    func retryAfterIsHonoured() {
        var policy = publishedPolicy(at: start)
        let attempt = start.addingTimeInterval(300)
        policy.recordStateChange(alertLevel: .none, at: attempt)
        policy.recordFailure(retryAfter: 120, at: attempt)
        #expect(policy.nextBuildDate() == attempt.addingTimeInterval(120))

        policy.recordStateChange(alertLevel: .red, at: attempt.addingTimeInterval(5))
        #expect(policy.nextBuildDate() == attempt.addingTimeInterval(120))

        policy.recordFailure(retryAfter: .infinity, at: attempt)
        #expect(policy.nextBuildDate() == attempt.addingTimeInterval(60))
    }

    @Test("A failed attempt without a pending change still schedules a retry")
    func failureSchedulesRetry() {
        var policy = publishedPolicy(at: start)
        let heartbeat = start.addingTimeInterval(15 * 60)
        policy.recordFailure(retryAfter: nil, at: heartbeat)
        #expect(policy.pendingChangeSince == heartbeat)
        #expect(policy.nextBuildDate() == heartbeat.addingTimeInterval(30))
    }

    @Test("No build is scheduled before the first availability probe, and escalation is immediate afterwards")
    func availabilityGate() {
        var policy = CompanionSyncPolicy()
        policy.recordStateChange(alertLevel: .red, at: start)
        #expect(policy.nextBuildDate() == nil)
        #expect(!policy.isBuildDue(at: start.addingTimeInterval(3_600)))

        policy.confirmSourceAvailability()
        #expect(policy.nextBuildDate() == start)
        #expect(policy.isBuildDue(at: start))

        var calm = CompanionSyncPolicy()
        calm.recordStateChange(alertLevel: .none, at: start)
        calm.confirmSourceAvailability()
        #expect(calm.nextBuildDate() == start.addingTimeInterval(60))
    }

    @Test("After a failed save the earlier payload is published again and retry state resets on success")
    func failureForgetsPublishedSignature() {
        var policy = publishedPolicy(at: start)
        let changeToB = start.addingTimeInterval(100)
        policy.recordStateChange(alertLevel: .none, at: changeToB)
        let attemptB = changeToB.addingTimeInterval(60)
        #expect(policy.decision(forSignature: signatureB, at: attemptB) == .publish)
        policy.recordFailure(retryAfter: nil, at: attemptB)
        #expect(policy.lastPublishedSignature == nil)

        policy.recordStateChange(alertLevel: .none, at: attemptB.addingTimeInterval(5))
        let retry = attemptB.addingTimeInterval(30)
        #expect(policy.nextBuildDate() == retry)
        #expect(policy.decision(forSignature: signatureA, at: retry) == .publish)

        policy.recordSuccess(signature: signatureA, alertLevel: .none, builtAt: retry, at: retry)
        #expect(policy.consecutiveFailures == 0)
        #expect(policy.retryNotBefore == nil)
        #expect(policy.pendingChangeSince == nil)
        #expect(policy.nextBuildDate() == retry.addingTimeInterval(15 * 60))

        let later = retry.addingTimeInterval(120)
        policy.recordStateChange(alertLevel: .none, at: later)
        #expect(policy.nextBuildDate() == later.addingTimeInterval(60))
    }

    @Test("A skipped build leaves later changes on the normal debounce")
    func skipKeepsDebounce() {
        var policy = publishedPolicy(at: start)
        let change = start.addingTimeInterval(100)
        policy.recordStateChange(alertLevel: .none, at: change)
        let build = change.addingTimeInterval(60)
        #expect(policy.decision(forSignature: signatureA, at: build) == .skipUnchanged)
        policy.recordSkip(builtAt: build)
        #expect(policy.consecutiveFailures == 0)
        #expect(policy.retryNotBefore == nil)
        #expect(policy.nextBuildDate() == start.addingTimeInterval(15 * 60))

        let next = build.addingTimeInterval(30)
        policy.recordStateChange(alertLevel: .none, at: next)
        #expect(policy.nextBuildDate() == next.addingTimeInterval(60))
        #expect(!policy.isBuildDue(at: next.addingTimeInterval(59)))
    }

    @Test("Only a running binary with the Quota container entitlement is eligible")
    func eligibility() {
        #expect(CompanionSyncEligibility.evaluate(containerIdentifiersEntitlement: nil) == .localBuild)
        #expect(CompanionSyncEligibility.evaluate(containerIdentifiersEntitlement: "iCloud.com.yuhanwang.quota") == .localBuild)
        #expect(CompanionSyncEligibility.evaluate(containerIdentifiersEntitlement: ["iCloud.com.example.other"]) == .localBuild)
        #expect(CompanionSyncEligibility.evaluate(containerIdentifiersEntitlement: ["iCloud.com.example.other", "iCloud.com.yuhanwang.quota"]) == .eligible)
        let bridged: NSArray = ["iCloud.com.yuhanwang.quota"]
        #expect(CompanionSyncEligibility.evaluate(containerIdentifiersEntitlement: bridged) == .eligible)
        #expect(CompanionSyncEligibility.current() == .localBuild)
    }

    @Test("Status lines match the settings copy")
    func statusText() {
        let now = start
        let zh = Locale(identifier: "zh-Hans")
        let en = Locale(identifier: "en")
        #expect(CompanionSyncStatus.off.displayText(now: now, locale: zh) == "已关闭")
        #expect(CompanionSyncStatus.off.displayText(now: now, locale: en) == "Off")
        #expect(CompanionSyncStatus.localBuild.displayText(now: now, locale: zh) == "本地构建，无法同步")
        #expect(CompanionSyncStatus.localBuild.displayText(now: now, locale: en) == "Local build, sync unavailable")
        #expect(CompanionSyncStatus.notSignedIn.displayText(now: now, locale: zh) == "未登录 iCloud")
        #expect(CompanionSyncStatus.synced(now.addingTimeInterval(-180)).displayText(now: now, locale: zh) == "已同步 · 3 分钟前")
        #expect(CompanionSyncStatus.synced(now.addingTimeInterval(-180)).displayText(now: now, locale: en) == "Synced · 3m ago")
        #expect(CompanionSyncStatus.synced(now.addingTimeInterval(-10)).displayText(now: now, locale: zh) == "已同步 · 刚刚")
        #expect(CompanionSyncStatus.failed(.quotaExceeded).displayText(now: now, locale: zh) == "iCloud 空间不足")
        #expect(CompanionSyncStatus.failed(.quotaExceeded).displayText(now: now, locale: en) == "iCloud storage full")
        #expect(CompanionSyncStatus.failed(.network).isError)
        #expect(CompanionSyncStatus.deletionFailed(.network).isError)
        #expect(!CompanionSyncStatus.notSignedIn.isError)
        #expect(!CompanionSyncStatus.localBuild.isError)
    }

    @Test("Sync preferences default to on and decode leniently")
    func preferences() throws {
        let defaults = UserPreferences()
        #expect(defaults.companionSyncEnabled)
        #expect(defaults.companionDeviceID == nil)
        #expect(defaults.companionRecordName == nil)

        let empty = try JSONDecoder().decode(UserPreferences.self, from: Data("{}".utf8))
        #expect(empty.companionSyncEnabled)

        let malformed = try JSONDecoder().decode(
            UserPreferences.self,
            from: Data(#"{"companionSyncEnabled":"no","companionDeviceID":"../../etc"}"#.utf8)
        )
        #expect(malformed.companionSyncEnabled)
        #expect(malformed.companionDeviceID == nil)

        let stored = try JSONDecoder().decode(
            UserPreferences.self,
            from: Data(#"{"companionSyncEnabled":false,"companionDeviceID":"6F9619FF-8B86-D011-B42D-00CF4FC964FF"}"#.utf8)
        )
        #expect(!stored.companionSyncEnabled)
        #expect(stored.companionDeviceID == "6f9619ff-8b86-d011-b42d-00cf4fc964ff")
        #expect(stored.companionRecordName == "mac-6f9619ff-8b86-d011-b42d-00cf4fc964ff")

        var generated = UserPreferences()
        generated.ensureCompanionDeviceID()
        let firstID = try #require(generated.companionDeviceID)
        generated.ensureCompanionDeviceID()
        #expect(generated.companionDeviceID == firstID)
        let roundTripped = try JSONDecoder().decode(UserPreferences.self, from: JSONEncoder().encode(generated))
        #expect(roundTripped.companionDeviceID == firstID)
        #expect(roundTripped.companionSyncEnabled)
    }
}
