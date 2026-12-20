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
    private(set) var isChangingLocalModel = false
    private(set) var localModelResult: LocalModelResult?
    private var localRequestID: UUID?
    private var localMonitor: Task<Void, Never>?
    private var verifiedMac: String?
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
        watch.onLocalModelRequest = { [weak self] command in
            guard let self else { return .unavailable }
            return await self.requestLocalModel(command)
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

    func setLocalModelEnabled(_ enabled: Bool) async {
        guard let model = cachedSnapshot?.localModel, model.remoteControlEnabled else { return }
        _ = await requestLocalModel(LocalModelCommand(revision: model.revision, enabled: enabled))
    }

    private func requestLocalModel(_ command: LocalModelCommand) async -> LocalModelResult {
        guard previewSnapshot == nil, command.isFresh(at: Date()) else { return .expired }
        guard !isChangingLocalModel else { return .busy }
        isChangingLocalModel = true
        localRequestID = command.id
        localModelResult = nil
        await refresh()
        guard localRequestID == command.id else { return .offline }
        guard status == .synced, let mac = verifiedMac, let user = CompanionPreferences.cachedUserHash,
              let snapshot = cachedSnapshot, Date().timeIntervalSince(snapshot.generatedAt) < CompanionSnapshot.staleAge else {
            return finishLocalRequest(.offline)
        }
        guard command.matches(snapshot.localModel, at: Date()) else { return finishLocalRequest(.expired) }
        let result = await CompanionCloudSync.send(command, to: mac, userHash: user)
        guard localRequestID == command.id else { return .offline }
        guard result == .accepted else { return finishLocalRequest(result) }
        localMonitor = Task { [weak self] in
            for interval in [3, 4, 5, 5, 6, 7, 9, 10, 11] {
                guard let self, self.localRequestID == command.id, !Task.isCancelled else { return }
                if self.resolveLocalRequest(command, mac: mac) { return }
                try? await Task.sleep(for: .seconds(interval))
                guard self.localRequestID == command.id, !Task.isCancelled else { return }
                if self.resolveLocalRequest(command, mac: mac) { return }
                await self.refresh()
                if !command.isFresh(at: Date()) { break }
            }
            guard let self, self.localRequestID == command.id, !self.resolveLocalRequest(command, mac: mac) else { return }
            self.finishLocalRequest(.expired)
        }
        return .accepted
    }

    private func resolveLocalRequest(_ command: LocalModelCommand, mac: String) -> Bool {
        guard status == .synced else { return false }
        guard mac == verifiedMac, let model = cachedSnapshot?.localModel, model.remoteControlEnabled else {
            finishLocalRequest(.unavailable)
            return true
        }
        if model.acknowledgedID == command.id, let result = model.result {
            finishLocalRequest(result)
            return true
        }
        if model.revision != command.revision {
            finishLocalRequest(.expired)
            return true
        }
        return false
    }

    @discardableResult
    private func finishLocalRequest(_ result: LocalModelResult?) -> LocalModelResult {
        localRequestID = nil
        localMonitor?.cancel()
        localMonitor = nil
        isChangingLocalModel = false
        localModelResult = result
        return result ?? .unavailable
    }

    func syncLanguage() {
        guard previewSnapshot == nil else { return }
        let languageCode = Self.currentLanguageCode
        if CompanionPreferences.appLanguage != languageCode {
            CompanionPreferences.appLanguage = languageCode
            WidgetCenter.shared.reloadAllTimelines()
        }
        if let cachedSnapshot { watch.update(snapshot: cachedSnapshot, languageCode: languageCode) }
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
        verifiedMac = nil
        finishLocalRequest(nil)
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
        verifiedMac = status == .synced ? result.selection.recordName : nil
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
        if cachedSnapshot != nil || !status.isFailure || status == .noAccount || status == .restricted {
            updateSurfaces()
        }
        if status.isFailure { return .failed }
        return previous != cachedSnapshot ? .newData : .noData
    }
}
