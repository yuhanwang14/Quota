import Foundation
import Testing
@testable import Quota
@testable import QuotaCore

private actor ControlledPublisher: CompanionPublishing {
    enum Event: Equatable {
        case started, cancelled, saved, deleted
    }

    private(set) var events = [Event]()
    private var pending: CheckedContinuation<Void, Never>?

    func accountState() async -> CompanionCloudAccountState { .available }

    func save(_ upload: CompanionCloudUpload) async throws(CompanionSyncError) {
        events.append(.started)
        if events.count == 1 {
            await withCheckedContinuation { pending = $0 }
        }
        guard !Task.isCancelled else {
            events.append(.cancelled)
            throw CompanionSyncError(failure: .temporarilyUnavailable)
        }
        events.append(.saved)
    }

    func resume() {
        pending?.resume()
        pending = nil
    }

    func deleteRecord(named recordName: String) async throws(CompanionSyncError) {
        events.append(.deleted)
    }

    func waitFor(_ event: Event) async throws {
        for _ in 0..<300 {
            if events.contains(event) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        resume()
        try #require(events.contains(event))
    }
}

@Suite("Companion publish consent")
@MainActor
struct CompanionPublishTests {
    @MainActor private final class Fixture {
        let transport = ControlledPublisher()
        var enabled = true
        var clock = Date(timeIntervalSince1970: 1_800_000_000)

        func controller() -> CompanionSyncController {
            CompanionSyncController(
                eligibility: .eligible,
                publisher: transport,
                nowProvider: {
                    defer { self.clock.addTimeInterval(61) }
                    return self.clock
                },
                isEnabledProvider: { self.enabled },
                inputProvider: {
                    CompanionSyncInput(
                        snapshot: CoordinatorSnapshot(hasProbedSourceAvailability: true),
                        preferences: UserPreferences(), timeZone: .gmt
                    )
                },
                recordNameProvider: { _ in "synthetic" },
                usageRefresher: {},
                disableSync: { self.enabled = false }
            )
        }
    }

    @Test("Disabling and immediately re-enabling sync leaves the first publish cancelled", arguments: [false, true])
    func cancelOnDisable(reenable: Bool) async throws {
        let fixture = Fixture()
        let controller = fixture.controller()
        let transport = fixture.transport
        controller.start()
        defer { controller.stop() }
        try await transport.waitFor(.started)
        fixture.enabled = false
        controller.reconcile()
        #expect(controller.status == .off)
        if reenable {
            fixture.enabled = true
            controller.reconcile()
        }
        await transport.resume()
        try await transport.waitFor(reenable ? .saved : .cancelled)
        let expected: [ControlledPublisher.Event] = reenable
            ? [.started, .cancelled, .started, .saved]
            : [.started, .cancelled]
        #expect(await transport.events == expected)
        if !reenable { #expect(controller.status == .off) }
    }

    @Test("Deletion waits for the old upload, then allows a new session")
    func deleteOrdersOperations() async throws {
        let fixture = Fixture()
        let controller = fixture.controller()
        let transport = fixture.transport
        controller.start()
        defer { controller.stop() }
        try await transport.waitFor(.started)
        controller.deleteCloudData()
        fixture.enabled = true
        controller.reconcile()
        #expect(controller.status == .deleting)
        #expect(await transport.events == [.started])
        await transport.resume()
        try await transport.waitFor(.saved)
        #expect(await transport.events == [.started, .cancelled, .deleted, .started, .saved])
    }
}
