import Foundation
import QuotaCore
import WidgetKit

@MainActor
final class DesktopWidgetPublisher {
    private var fingerprint: CompanionStateFingerprint?
    private var pending: CompanionSyncInput?
    private var refresh: Task<Void, Never>?
    private var task: Task<Void, Never>?
    private var lastWrite: Date?
    private let enabled = Bundle.main.builtInPlugInsURL.map {
        FileManager.default.fileExists(atPath: $0.appending(path: "QuotaMacWidgets.appex").path)
    } ?? false

    func start(usage: @escaping @MainActor () async -> Void) {
        guard enabled, refresh == nil else { return }
        refresh = Task {
            while !Task.isCancelled {
                if !ProcessInfo.processInfo.isLowPowerModeEnabled,
                   let widgets = try? await WidgetCenter.shared.currentConfigurations(),
                   widgets.contains(where: { $0.kind == "QuotaUsage" || $0.family == .systemLarge }) {
                    await usage()
                }
                try? await Task.sleep(for: .seconds(CompanionSyncPolicy.usageRefreshInterval))
            }
        }
    }

    func schedule(snapshot: CoordinatorSnapshot, preferences: UserPreferences, timeZone: TimeZone) {
        guard enabled, snapshot.hasProbedSourceAvailability else { return }
        let now = Date()
        let next = CompanionStateFingerprint(snapshot: snapshot, preferences: preferences, now: now, timeZone: timeZone)
        guard next != fingerprint || now.timeIntervalSince(lastWrite ?? .distantPast) > 900 else { return }
        fingerprint = next
        pending = CompanionSyncInput(snapshot: snapshot, preferences: preferences, timeZone: timeZone)
        guard task == nil else { return }
        task = Task { [weak self] in
            while let self, self.pending != nil {
                let delay = self.lastWrite.map { max(0, 60 + $0.timeIntervalSinceNow) } ?? 2
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let input = self.pending else { break }
                self.pending = nil
                let now = Date()
                let result = await Task.detached(priority: .utility) {
                    let reports = CompanionSnapshotProjector.overviewReports(
                        for: input.snapshot, preferences: input.preferences, now: now,
                        timeZone: input.timeZone, ranges: [.today, .sevenDays]
                    )
                    return CompanionSnapshotProjector.project(
                        snapshot: input.snapshot, preferences: input.preferences, usageReports: reports,
                        now: now, timeZone: input.timeZone
                    )
                }.value
                guard !Task.isCancelled else { break }
                self.lastWrite = now
                do {
                    try DesktopWidgetCache.write(result)
                    WidgetCenter.shared.reloadAllTimelines()
                } catch {
                    self.fingerprint = nil
                    NSLog("Quota desktop widget cache unavailable")
                }
            }
            self?.task = nil
        }
    }

    func syncLanguageCode(_ code: String, forceReload: Bool) {
        guard enabled else { return }
        let previous = DesktopWidgetCache.readLanguageCode()
        if previous != code {
            DesktopWidgetCache.writeLanguageCode(code)
            WidgetCenter.shared.reloadAllTimelines()
        } else if forceReload {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func stop() {
        refresh?.cancel()
        refresh = nil
        task?.cancel()
        pending = nil
        fingerprint = nil
    }
}
