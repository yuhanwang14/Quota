import Foundation
import QuotaCore

@MainActor
final class ClientHistoryController {
    typealias Read = @Sendable (TimeZone, Set<DataSourceKind>) async -> ClientUsageHistory
    private let read: Read
    private(set) var history: ClientUsageHistory?
    private(set) var updatedAt: Date?
    private var active = false
    private var asleep = false
    private var task: Task<Void, Never>?
    private var disabled: Set<DataSourceKind> = []
    private var timeZone = TimeZone.current
    var onChange: @MainActor () -> Void = {}

    convenience init() {
        let reader = ClientUsageReader()
        self.init { await reader.readPriced(timeZone: $0, disabled: $1, using: .shared) }
    }

    init(read: @escaping Read) {
        self.read = read
    }

    func start(timeZone: TimeZone, disabled: Set<DataSourceKind>) {
        active = true
        asleep = false
        refresh(timeZone: timeZone, disabled: disabled)
    }

    func stop() {
        active = false
        task?.cancel()
        task = nil
        history = nil
        updatedAt = nil
    }

    func setAsleep(_ value: Bool) {
        guard asleep != value else { return }
        asleep = value
        if value { task?.cancel() } else { refresh() }
    }

    func refresh(timeZone: TimeZone? = nil, disabled: Set<DataSourceKind>? = nil, ifOlderThan interval: TimeInterval = 0) {
        if let disabled {
            self.disabled = disabled
            history = history?.excluding(disabled)
        }
        if let timeZone, timeZone != self.timeZone {
            self.timeZone = timeZone
            history = nil
            updatedAt = nil
        }
        guard active, !asleep else { return }
        if let updatedAt, interval > 0, abs(updatedAt.timeIntervalSinceNow) < interval { return }
        task?.cancel()
        task = Task { [weak self, read, timeZone = self.timeZone, disabled = self.disabled] in
            while !Task.isCancelled {
                let next = await read(timeZone, disabled)
                guard !Task.isCancelled, self != nil else { return }
                self?.publish(next.excluding(disabled))
                if DataSourceKind.meteredClients.isSubset(of: disabled) { return }
                do { try await Task.sleep(for: .seconds(90), tolerance: .seconds(5)) }
                catch { return }
            }
        }
    }

    private func publish(_ next: ClientUsageHistory) {
        let previous = history
        updatedAt = Date()
        history = next
        if next != previous || next.hasUsage { onChange() }
    }
}
