import Foundation
import QuotaCore

@MainActor
final class LocalModelController {
    typealias ReadLog = @Sendable (TimeZone) async -> LocalModelLog?

    private(set) var snapshot: LocalModelSnapshot?
    var onChange: @MainActor () -> Void = {}
    private let readLog: ReadLog
    private let now: @MainActor () -> Date
    private var monitoringTask: Task<Void, Never>?
    private var active = false
    private var asleep = false
    private var timeZone = TimeZone.current
    private var lastRead: Date?

    convenience init() {
        let reader = LocalModelUsageReader()
        self.init(readLog: { await reader.read(timeZone: $0) })
    }

    init(readLog: @escaping ReadLog, now: @escaping @MainActor () -> Date = { Date() }) {
        self.readLog = readLog
        self.now = now
    }

    func start(timeZone: TimeZone) {
        active = true
        asleep = false
        refresh(timeZone: timeZone)
    }

    func stop() {
        active = false
        monitoringTask?.cancel()
        monitoringTask = nil
        snapshot = nil
        lastRead = nil
    }

    func setAsleep(_ sleep: Bool) {
        guard asleep != sleep else { return }
        asleep = sleep
        if sleep {
            monitoringTask?.cancel()
            monitoringTask = nil
        } else {
            refresh()
        }
    }

    func refresh(timeZone: TimeZone? = nil, ifOlderThan interval: TimeInterval = 0) {
        if let timeZone, timeZone != self.timeZone {
            self.timeZone = timeZone
            snapshot = nil
            lastRead = nil
        }
        guard active, !asleep else { return }
        if let lastRead, interval > 0, abs(now().timeIntervalSince(lastRead)) < interval { return }
        monitoringTask?.cancel()
        monitoringTask = Task { [weak self, readLog, zone = self.timeZone] in
            while !Task.isCancelled {
                let log = await readLog(zone)
                guard !Task.isCancelled, self != nil else { return }
                self?.publish(log, zone: zone)
                do {
                    try await Task.sleep(for: .seconds(log == nil ? 120 : 15), tolerance: .milliseconds(250))
                } catch { return }
            }
        }
    }

    private func publish(_ log: LocalModelLog?, zone: TimeZone) {
        lastRead = now()
        let next = log.flatMap { log -> LocalModelSnapshot? in
            guard !log.days.isEmpty || log.unassigned.requests > 0 else { return nil }
            return LocalModelSnapshot(
                history: LocalModelHistory(log: log, timeZone: zone),
                updatedAt: log.updatedAt
            )
        }
        guard next != snapshot else { return }
        snapshot = next
        onChange()
    }
}
