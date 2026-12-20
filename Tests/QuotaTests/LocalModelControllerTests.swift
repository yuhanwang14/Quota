import Foundation
import Testing
@testable import Quota
@testable import QuotaCore

@Suite("Mac native Splash history")
@MainActor
struct LocalModelControllerTests {
    @MainActor
    private final class Fixture {
        var now = Date(timeIntervalSince1970: 1_704_110_400)
        var reads = 0
        var updates = 0
        var log: LocalModelLog?
        let usage = LocalModelMetrics(requests: 1, inputTokens: 17, outputTokens: 4)

        lazy var controller: LocalModelController = {
            let controller = LocalModelController(
                readLog: { [weak self] _ in await self?.read() },
                now: { [weak self] in self?.now ?? .distantPast }
            )
            controller.onChange = { [weak self] in self?.updates += 1 }
            return controller
        }()

        private func read() -> LocalModelLog? {
            reads += 1
            return log
        }
    }

    private func eventually(_ test: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !test(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
        try #require(test())
    }

    @Test("Empty installations stay invisible and unchanged metrics do not redraw the panel")
    func discovery() async throws {
        let fixture = Fixture()
        let controller = fixture.controller
        controller.start(timeZone: .gmt)
        defer { controller.stop() }
        try await eventually { fixture.reads == 1 }
        fixture.log = LocalModelLog(startedAt: fixture.now, updatedAt: fixture.now, days: [:])
        controller.refresh()
        try await eventually { fixture.reads == 2 }
        #expect(controller.snapshot == nil && fixture.updates == 0)
        fixture.log = LocalModelLog(startedAt: fixture.now, updatedAt: fixture.now, days: ["2024-01-01": fixture.usage])
        controller.refresh()
        try await eventually { fixture.updates == 1 }
        #expect(controller.snapshot?.history.days["2024-01-01"] == fixture.usage)
        controller.refresh()
        try await eventually { fixture.reads == 4 }
        fixture.log = nil
        controller.refresh()
        try await eventually { controller.snapshot == nil }
        #expect(fixture.updates == 2)
    }

    @Test("Sleep pauses file reads and waking picks up timezone and usage changes")
    func sleepAndWake() async throws {
        let fixture = Fixture()
        let controller = fixture.controller
        controller.start(timeZone: .gmt)
        try await eventually { fixture.reads == 1 }
        controller.refresh(ifOlderThan: 4)
        controller.setAsleep(true)
        let zone = try #require(TimeZone(secondsFromGMT: 3600))
        controller.refresh(timeZone: zone)
        fixture.log = LocalModelLog(startedAt: fixture.now, updatedAt: fixture.now, days: [:], unassigned: fixture.usage)
        await Task.yield()
        #expect(fixture.reads == 1)
        controller.setAsleep(false)
        try await eventually { fixture.updates == 1 }
        #expect(controller.snapshot?.history.timeZone == zone)
        #expect(controller.snapshot?.history.unassigned == fixture.usage)
        controller.stop()
        controller.refresh()
        await Task.yield()
        #expect(controller.snapshot == nil && fixture.reads == 2)
    }
}
