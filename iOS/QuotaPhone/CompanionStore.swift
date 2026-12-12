import Observation
import QuotaShared
import SwiftUI
import WidgetKit

@MainActor
@Observable
final class CompanionStore {
    private(set) var cachedSnapshot: CompanionSnapshot?
    private(set) var demoSnapshot = CompanionSnapshot.demo()
    private(set) var showsDemoSnapshot: Bool
    private(set) var status: CompanionSyncStatus = .idle
    private(set) var isSyncing = false
    private var refreshTask: Task<UIBackgroundFetchResult, Never>?
    @ObservationIgnored private var accountObserver: (any NSObjectProtocol)?

    init() {
        cachedSnapshot = CompanionSnapshotCache.load()
        showsDemoSnapshot = LaunchArguments.showsDemoSnapshot || CompanionPreferences.showsDemoSnapshot
        accountObserver = NotificationCenter.default.addObserver(
            forName: CompanionCloudSync.accountChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            CompanionCloudSync.forgetSubscription()
            Task { @MainActor in
                await self?.refresh()
            }
        }
    }

    var snapshot: CompanionSnapshot? {
        showsDemoSnapshot ? demoSnapshot : cachedSnapshot
    }

    func setShowsDemoSnapshot(_ isOn: Bool) {
        demoSnapshot = CompanionSnapshot.demo()
        showsDemoSnapshot = isOn
        CompanionPreferences.showsDemoSnapshot = isOn
        WidgetCenter.shared.reloadAllTimelines()
    }

    @discardableResult
    func refresh() async -> UIBackgroundFetchResult {
        if let refreshTask {
            return await refreshTask.value
        }
        let task = Task { await performRefresh() }
        refreshTask = task
        let result = await task.value
        refreshTask = nil
        return result
    }

    private func performRefresh() async -> UIBackgroundFetchResult {
        isSyncing = true
        defer { isSyncing = false }
        demoSnapshot = CompanionSnapshot.demo()
        status = await CompanionCloudSync.sync()
        let latest = CompanionSnapshotCache.load()
        let changed = latest != cachedSnapshot
        cachedSnapshot = latest
        if status.isFailure {
            return .failed
        }
        return changed ? .newData : .noData
    }
}
