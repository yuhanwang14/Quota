import Observation
import QuotaShared
import SwiftUI
import WidgetKit

@MainActor
@Observable
final class CompanionStore {
    let live = LiveSession()
    let watch = WatchRelay()
    private let previewSnapshot = LaunchArguments.previewSnapshot
    private(set) var cachedSnapshot: CompanionSnapshot?
    private(set) var status: CompanionSyncStatus = .idle
    private(set) var isSyncing = false
    private var refreshTask: Task<UIBackgroundFetchResult, Never>?
    @ObservationIgnored private var accountObserver: (any NSObjectProtocol)?

    var snapshot: CompanionSnapshot? { previewSnapshot ?? cachedSnapshot }

    private static var currentLanguageCode: String {
        let preferred = Bundle.main.preferredLocalizations.first
        return AppLocalization.resolveLanguageCode(preferredLanguages: preferred.map { [$0] } ?? [])
    }

    init() {
        guard previewSnapshot == nil else {
            status = .synced
            return
        }
        if CompanionPreferences.legacyDemoEnabled {
            WidgetCenter.shared.reloadAllTimelines()
        }
        live.endLegacyExamples()
        accountObserver = NotificationCenter.default.addObserver(
            forName: CompanionCloudSync.accountChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshTask?.cancel()
                self.refreshTask = nil
                self.clearAccount()
                self.updateSurfaces()
                self.status = .idle
                await self.refresh()
            }
        }
    }

    func syncLanguage() {
        guard previewSnapshot == nil else { return }
        let languageCode = Self.currentLanguageCode
        if CompanionPreferences.appLanguage != languageCode {
            CompanionPreferences.appLanguage = languageCode
            WidgetCenter.shared.reloadAllTimelines()
        }
        watch.update(snapshot: cachedSnapshot, languageCode: languageCode)
    }

    @discardableResult
    func refresh() async -> UIBackgroundFetchResult {
        guard previewSnapshot == nil else { return .noData }
        if let refreshTask {
            return await refreshTask.value
        }
        let task = Task { () -> UIBackgroundFetchResult in
            isSyncing = true
            let result = await performRefresh()
            if !Task.isCancelled {
                isSyncing = false
                refreshTask = nil
            }
            return result
        }
        refreshTask = task
        return await task.value
    }

    private func updateSurfaces() {
        live.update(snapshot: cachedSnapshot)
        watch.update(snapshot: cachedSnapshot, languageCode: Self.currentLanguageCode)
    }

    private func clearAccount() {
        CompanionPreferences.subscribedUserHash = nil
        clearSnapshot()
    }

    private func clearSnapshot() {
        live.finish()
        cachedSnapshot = nil
        CompanionSnapshotCache.remove()
        _ = CompanionPreferences.removeLegacyDemoPreference()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func restoreVerifiedSnapshot(for userHash: String) {
        guard !Task.isCancelled else { return }
        if let previous = CompanionPreferences.cachedUserHash, previous != userHash {
            clearAccount()
        }
        cachedSnapshot = CompanionSnapshotCache.load(for: userHash)
        if CompanionPreferences.removeLegacyDemoPreference() {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func performRefresh() async -> UIBackgroundFetchResult {
        let previous = cachedSnapshot
        let result = await CompanionCloudSync.sync { [weak self] userHash in
            self?.restoreVerifiedSnapshot(for: userHash)
        }
        guard !Task.isCancelled else { return .noData }
        status = result.status
        if result.subscribed {
            CompanionPreferences.subscribedUserHash = result.userHash
        }
        switch status {
        case .noAccount, .restricted:
            clearAccount()
        case .nothingSynced:
            clearSnapshot()
        default:
            if let userHash = result.userHash, let snapshot = result.selection.snapshot,
               let payload = result.selection.payload, snapshot != cachedSnapshot {
                do {
                    try CompanionSnapshotCache.save(payload, for: userHash)
                    cachedSnapshot = snapshot
                    WidgetCenter.shared.reloadAllTimelines()
                } catch {
                    status = .unavailable
                }
            }
        }
        updateSurfaces()
        if status.isFailure { return .failed }
        return previous != cachedSnapshot ? .newData : .noData
    }
}
