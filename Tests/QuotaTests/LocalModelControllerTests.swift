import Foundation
import Testing
@testable import Quota
@testable import QuotaCore

@Suite("Mac local service control")
@MainActor
struct LocalModelControllerTests {
    @MainActor
    private final class Fixture {
        var now = Date(timeIntervalSince1970: 1_704_110_400)
        var state: LocalModelState? = .off
        var probes = 0
        var reads = 0
        var actions: [Bool] = []
        var beforeAction: (@MainActor () -> Void)?
        var busy = false
        let usage = LocalModelMetrics(requests: 1, inputTokens: 17, outputTokens: 4)
        lazy var controller = LocalModelController(
            probe: { [weak self] in await self?.probe() },
            readLog: { [weak self] _ in await self?.read() },
            setEnabled: { [weak self] enabled, authorize in
                guard let self else { throw LocalModelActionError.unavailable }
                return try await self.set(enabled, authorize: authorize)
            },
            now: { [weak self] in self?.now ?? .distantPast }
        )

        private func probe() -> LocalModelState? {
            probes += 1
            return state
        }

        private func read() -> LocalModelLog {
            reads += 1
            return LocalModelLog(startedAt: now, updatedAt: now, days: ["2024-01-01": usage])
        }

        private func set(_ enabled: Bool, authorize: LocalModelService.Authorization) throws -> LocalModelState {
            beforeAction?()
            guard authorize() else { throw LocalModelActionError.expired }
            if busy { throw LocalModelActionError.busy }
            actions.append(enabled)
            let next: LocalModelState = enabled ? .idle : .off
            state = next
            return next
        }

        func command(_ enabled: Bool) throws -> LocalModelCommand {
            let revision = try #require(controller.snapshot?.summary.revision)
            return LocalModelCommand(revision: revision, enabled: enabled, now: now)
        }
    }

    private func eventually(_ test: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !test(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
        try #require(test())
    }

    @Test("Discovery is silent on an unconfigured Mac and removes everything upon uninstall")
    func discovery() async throws {
        let service = Fixture()
        service.state = nil
        let controller = service.controller
        controller.start(remoteAllowed: true, timeZone: .gmt)
        defer { controller.stop() }
        try await eventually { service.probes > 0 }
        #expect(controller.snapshot == nil && service.reads == 0)
        service.state = .off
        controller.refresh()
        try await eventually { controller.snapshot?.summary.today == service.usage }
        #expect(service.actions.isEmpty)
        service.state = nil
        controller.refresh()
        try await eventually { controller.snapshot == nil }
        controller.change(to: true)
        #expect(!controller.isChanging && service.actions.isEmpty)
    }

    @Test("A phone action is acknowledged once, and manual changes invalidate pending phone revisions")
    func commands() async throws {
        let service = Fixture()
        let controller = service.controller
        controller.start(remoteAllowed: true, timeZone: .gmt)
        defer { controller.stop() }
        try await eventually { controller.snapshot != nil }
        let command = try service.command(true)
        controller.change(to: true, command: command)
        controller.change(to: true, command: command)
        try await eventually { !controller.isChanging }
        #expect(controller.snapshot?.summary.acknowledgedID == command.id)
        #expect(controller.snapshot?.summary.result == .accepted)
        #expect(controller.snapshot?.summary.state == .idle)
        controller.change(to: true, command: command)
        #expect(!controller.isChanging && service.actions == [true])
        let stale = try service.command(false)
        controller.change(to: false)
        try await eventually { !controller.isChanging }
        controller.change(to: false, command: stale)
        #expect(!controller.isChanging && service.actions == [true, false])
        #expect(controller.snapshot?.summary.today == service.usage)
    }

    @Test("Permission, iCloud identity, sleep and TTL are verified again after the status check")
    func revoke() async throws {
        for reason in ["permission", "identity", "sleep", "timeout"] {
            let service = Fixture()
            let controller = service.controller
            controller.start(remoteAllowed: true, timeZone: .gmt)
            defer { controller.stop() }
            try await eventually { controller.snapshot != nil }
            let command = try service.command(true)
            service.beforeAction = { [weak controller, weak service] in
                switch reason {
                case "permission": controller?.setRemoteAllowed(false)
                case "identity": controller?.resetControl()
                case "sleep": controller?.setAsleep(true)
                default: service?.now.addTimeInterval(LocalModelCommand.lifetime)
                }
            }
            controller.change(to: true, command: command)
            try await eventually { !controller.isChanging }
            if reason == "sleep" { controller.setAsleep(false) }
            controller.change(to: true, command: command)
            #expect(!controller.isChanging && service.actions.isEmpty)
            #expect(controller.snapshot?.summary.revision != command.revision)
            if reason == "timeout" {
                #expect(controller.snapshot?.summary.result == .expired)
            } else {
                #expect(controller.snapshot?.summary.acknowledgedID == nil)
            }
        }
    }

    @Test("Active requests refuse to stop, and turning off remote control leaves local control available")
    func busy() async throws {
        let service = Fixture()
        service.state = .ready
        service.busy = true
        let controller = service.controller
        controller.start(remoteAllowed: true, timeZone: .gmt)
        defer { controller.stop() }
        try await eventually { controller.snapshot != nil }
        let stop = try service.command(false)
        controller.change(to: false, command: stop)
        try await eventually { !controller.isChanging }
        #expect(controller.snapshot?.summary.result == .busy)
        #expect(controller.snapshot?.summary.acknowledgedID == stop.id)
        #expect(controller.snapshot?.summary.state == .ready)
        service.busy = false
        controller.setRemoteAllowed(false)
        controller.change(to: false, command: try service.command(false))
        #expect(!controller.isChanging && service.actions.isEmpty)
        controller.change(to: false)
        try await eventually { !controller.isChanging }
        #expect(service.actions == [false])
        #expect(controller.snapshot?.summary.remoteControlEnabled == false)
    }
}
