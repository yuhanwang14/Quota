import Foundation
import Testing
@testable import QuotaShared

@Suite("Companion identity transitions")
@MainActor
struct CompanionAccountSessionTests {
    @MainActor private final class Relay {
        var context: [String: Data] = [:]
        var invalidations = 0

        func reset() {
            invalidations += 1
            context = (try? WatchSummary.context(snapshot: nil, isExample: false)) ?? [:]
        }
    }

    @Test("The Watch gets an empty context at verification even when the second fetch never completes")
    func accountReplacement() throws {
        let relay = Relay()
        let session = CompanionAccountSession { relay.reset() }
        session.verify("A", cachedUser: "A")
        relay.context = try WatchSummary.context(snapshot: .demo(), isExample: false)
        session.verify("A", cachedUser: nil)
        #expect(relay.invalidations == 0)
        #expect(WatchSummary.read(relay.context) != nil)
        session.verify("B", cachedUser: nil)
        #expect(relay.invalidations == 1)
        #expect(relay.context[WatchSummary.contextKey] == Data())
        session.verify("B", cachedUser: "B")
        #expect(relay.invalidations == 1)
        session.clear()
        #expect(relay.invalidations == 2)
    }

    @Test("An older cancelled verification cannot invalidate a new session")
    func cancelledVerification() async {
        let relay = Relay()
        let session = CompanionAccountSession { relay.reset() }
        session.verify("B", cachedUser: "A")
        #expect(relay.invalidations == 1)
        let old = Task { @MainActor in session.verify("A", cachedUser: "B") }
        old.cancel()
        await old.value
        session.verify("B", cachedUser: nil)
        #expect(relay.invalidations == 1)
    }
}
