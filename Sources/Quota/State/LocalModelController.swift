import Foundation
import Observation
import QuotaCore

@MainActor
@Observable
final class LocalModelController {
    typealias Probe = @Sendable () async -> LocalModelState?
    typealias ReadLog = @Sendable (TimeZone) async -> LocalModelLog?
    typealias SetEnabled = @Sendable (Bool, @escaping LocalModelService.Authorization) async throws -> LocalModelState

    private(set) var snapshot: LocalModelSnapshot?
    private(set) var isChanging = false
    private(set) var result: LocalModelResult?
    @ObservationIgnored var onChange: @MainActor () -> Void = {}
    @ObservationIgnored private let probe: Probe
    @ObservationIgnored private let readLog: ReadLog
    @ObservationIgnored private let setEnabled: SetEnabled
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var revision = UUID()
    @ObservationIgnored private var acknowledgedID: UUID?
    @ObservationIgnored private var acknowledgement: LocalModelResult?
    @ObservationIgnored private var monitoringTask: Task<Void, Never>?
    @ObservationIgnored private var actionTask: Task<Void, Never>?
    @ObservationIgnored private var remoteAllowed = false
    @ObservationIgnored private var active = false
    @ObservationIgnored private var asleep = false
    @ObservationIgnored private var timeZone = TimeZone.current
    @ObservationIgnored private var lastProbe: Date?

    convenience init() {
        let service = LocalModelService()
        let reader = LocalModelUsageReader()
        self.init(
            probe: { await service.probe() },
            readLog: { await reader.read(timeZone: $0) },
            setEnabled: { try await service.setEnabled($0, authorize: $1) }
        )
    }

    init(
        probe: @escaping Probe,
        readLog: @escaping ReadLog,
        setEnabled: @escaping SetEnabled,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.probe = probe
        self.readLog = readLog
        self.setEnabled = setEnabled
        self.now = now
    }

    func start(remoteAllowed: Bool, timeZone: TimeZone) {
        self.remoteAllowed = remoteAllowed
        self.timeZone = timeZone
        active = true
        asleep = false
        refresh()
    }

    func stop() {
        active = false
        monitoringTask?.cancel()
        monitoringTask = nil
        actionTask?.cancel()
        actionTask = nil
        isChanging = false
        snapshot = nil
        resetControl()
    }

    func setRemoteAllowed(_ enabled: Bool) {
        guard remoteAllowed != enabled else { return }
        remoteAllowed = enabled
        resetControl()
    }

    func resetControl() {
        revision = UUID()
        acknowledgedID = nil
        acknowledgement = nil
        result = nil
        if let snapshot { publish(state: snapshot.summary.state, history: snapshot.history, updatedAt: snapshot.updatedAt) }
    }

    func setAsleep(_ sleep: Bool) {
        guard asleep != sleep else { return }
        asleep = sleep
        resetControl()
        if sleep {
            monitoringTask?.cancel()
            monitoringTask = nil
        } else {
            refresh()
        }
    }

    func refresh(timeZone: TimeZone? = nil, ifOlderThan interval: TimeInterval = 0) {
        if let timeZone { self.timeZone = timeZone }
        guard active, !asleep, !isChanging else { return }
        if let lastProbe, interval > 0, abs(now().timeIntervalSince(lastProbe)) < interval { return }
        schedule(in: 0)
    }

    private func schedule(in seconds: TimeInterval) {
        monitoringTask?.cancel()
        guard active, !asleep, !isChanging else { return }
        monitoringTask = Task { [weak self] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds), tolerance: .milliseconds(250)) }
            guard !Task.isCancelled, let self else { return }
            let state = await self.probe()
            guard !Task.isCancelled else { return }
            self.lastProbe = self.now()
            guard let state else {
                if self.snapshot != nil {
                    self.snapshot = nil
                    self.resetControl()
                    self.onChange()
                }
                self.schedule(in: 120)
                return
            }
            let zone = self.timeZone
            let log = await self.readLog(zone)
            guard !Task.isCancelled, self.active, !self.isChanging, self.timeZone == zone else { return }
            let history = log.map { LocalModelHistory(days: $0.days, timeZone: zone, unassigned: $0.unassigned) }
            if let old = self.snapshot?.summary.state, old.isEnabled != state.isEnabled {
                self.revision = UUID()
                self.result = nil
            }
            self.publish(state: state, history: history, updatedAt: log?.updatedAt)
            self.schedule(in: state == .starting ? 2 : (state == .off ? 45 : 15))
        }
    }

    func change(to enabled: Bool, command: LocalModelCommand? = nil) {
        guard active, !asleep, !isChanging, let current = snapshot,
              current.summary.state != .unavailable, current.summary.state != .starting else { return }
        if let command {
            guard remoteAllowed, command.enabled == enabled, command.matches(current.summary, at: now()) else { return }
        }
        monitoringTask?.cancel()
        isChanging = true
        result = nil
        let previousRevision = revision
        actionTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            var state = current.summary.state
            let outcome: LocalModelResult
            if let command, !command.matches(self.snapshot?.summary, at: self.now()) {
                outcome = .expired
            } else {
                do {
                    state = try await self.setEnabled(enabled) { [weak self] in
                        guard let self, self.active, !self.asleep else { return false }
                        guard let command else { return true }
                        return self.remoteAllowed && command.matches(self.snapshot?.summary, at: self.now())
                    }
                    outcome = state.isEnabled == enabled ? .accepted : .unavailable
                } catch LocalModelActionError.expired {
                    outcome = .expired
                } catch LocalModelActionError.busy {
                    outcome = .busy
                } catch {
                    outcome = .unavailable
                }
            }
            guard !Task.isCancelled, self.active else { return }
            self.isChanging = false
            self.actionTask = nil
            if command != nil, previousRevision != self.revision {
                self.schedule(in: 0)
                return
            }
            self.result = outcome
            if previousRevision == self.revision {
                self.acknowledgedID = command?.id
                self.acknowledgement = command == nil ? nil : outcome
            }
            self.revision = UUID()
            self.publish(state: state, history: current.history, updatedAt: current.updatedAt)
            self.schedule(in: outcome == .accepted ? 1 : 0)
        }
    }

    private func publish(state: LocalModelState, history: LocalModelHistory?, updatedAt: Date?) {
        let summary = LocalModelSummary(
            state: state, revision: revision, remoteControlEnabled: remoteAllowed && !asleep,
            acknowledgedID: acknowledgedID, result: acknowledgement, usage: history?.metrics(at: now()) ?? [:]
        )
        let next = LocalModelSnapshot(summary: summary, history: history, updatedAt: updatedAt)
        if next != snapshot {
            snapshot = next
            onChange()
        }
    }
}
